import CoreLocation
import Foundation
import Testing
@testable import Echo

/// A map with several places from any agent (2026-12-11): a ```geojson block drawn as a map
/// card (`GeoJSONMap`), a trip through stops (`ReplyCard.Route.via`), and its directions in
/// Apple Maps with every stop on the way.
struct GeoJSONMapTests {
    @Test func pointsArePinsInLongitudeLatitudeOrder() throws {
        let map = try #require(GeoJSONMap.map("""
        {"type": "FeatureCollection", "title": "Coffee in Lisbon", "features": [
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-9.1393, 38.7139]},
           "properties": {"name": "Rossio Roasters", "address": "Rua das Portas de Santo Antão 136", "description": "Best flat white"}},
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-9.13, 38.71]}, "properties": {}}
        ]}
        """))
        #expect(map.title == "Coffee in Lisbon")
        #expect(map.route == nil && map.shapes == nil)
        #expect(map.places.count == 2)
        let first = map.places[0]
        #expect(first.name == "Rossio Roasters" && first.latitude == 38.7139 && first.longitude == -9.1393, "GeoJSON writes longitude first")
        #expect(first.address == "Rua das Portas de Santo Antão 136" && first.note == "Best flat white")
        #expect(map.places[1].name == "Place 2", "a pin with no name of its own")
    }

    @Test func linesAndAreasAreDrawnAndAnAddressIsEnough() throws {
        let map = try #require(GeoJSONMap.map("""
        {"type": "FeatureCollection", "features": [
          {"type": "Feature", "geometry": null, "properties": {"name": "Ferry Building", "address": "1 Ferry Building, San Francisco"}},
          {"type": "Feature", "geometry": {"type": "LineString", "coordinates": [[-122.39, 37.79], [-122.42, 37.80], [-122.45, 37.81]]}, "properties": {"name": "Walk"}},
          {"type": "Feature", "geometry": {"type": "Polygon", "coordinates": [[[-122.51, 37.77], [-122.45, 37.77], [-122.45, 37.76], [-122.51, 37.76], [-122.51, 37.77]]]}, "properties": {"name": "Golden Gate Park"}},
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [500, 37]}, "properties": {"name": "Nowhere"}}
        ]}
        """))
        #expect(map.places.map(\.name) == ["Ferry Building"], "a point off the earth isn't drawn")
        #expect(map.places[0].hasCoordinate == false, "looked up by its address on the phone")
        let shapes = try #require(map.shapes)
        #expect(shapes.map(\.kind) == [.line, .area])
        #expect(shapes[0].points.first == [37.79, -122.39], "kept as latitude, longitude")
        #expect(shapes[1].name == "Golden Gate Park")
    }

    @Test func aRouteMakesItATripThroughItsPointsInOrder() throws {
        let map = try #require(GeoJSONMap.map("""
        {"type": "FeatureCollection", "route": "driving", "title": "Coast drive", "features": [
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-122.4194, 37.7749]}, "properties": {"name": "San Francisco"}},
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-121.8947, 36.6002]}, "properties": {"name": "Monterey"}},
          {"type": "Feature", "geometry": null, "properties": {"name": "Big Sur", "address": "Big Sur, CA"}},
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-118.2437, 34.0522]}, "properties": {"name": "Los Angeles"}}
        ]}
        """))
        let route = try #require(map.route)
        #expect(route.isTrip && route.mode == .driving)
        #expect(route.stops.map(\.name) == ["San Francisco", "Monterey", "Big Sur", "Los Angeles"])
        #expect(map.places.isEmpty, "the stops are the pins")
        #expect(GeoJSONMap.map(#"{"type": "FeatureCollection", "route": true, "features": [{"type": "Feature", "geometry": {"type": "Point", "coordinates": [0, 0]}, "properties": {"name": "A"}}, {"type": "Feature", "geometry": {"type": "Point", "coordinates": [1, 1]}, "properties": {"name": "B"}}]}"#)?.route?.isTrip == false,
                "two places: from one to the other, no stops between")
    }

    @Test func whatItCantDrawStaysCode() {
        #expect(GeoJSONMap.map("not json") == nil)
        #expect(GeoJSONMap.map(#"{"type": "FeatureCollection", "features": []}"#) == nil)
        #expect(GeoJSONMap.map(#"{"hello": "world"}"#) == nil)
        #expect(GeoJSONMap.map(#"{"type": "Point", "coordinates": [-9.14, 38.71]}"#)?.places.count == 1, "a bare geometry is drawn too")
    }

    @Test func aCardsTripReadsItsStops() throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"type": "map", "route": {"from": {"name": "San Francisco"}, "to": {"name": "Los Angeles"}, "via": ["Monterey", {"name": "Big Sur"}, {}], "mode": "driving"}}
        """.utf8))
        guard case let .map(map) = ReplyCards.card(value) else { Issue.record("not a map"); return }
        #expect(map.route?.via?.map(\.name) == ["Monterey", "Big Sur"], "a stop with no name is left out")
        #expect(map.route?.stops.count == 4)
        // One without stops is the A-to-B route it always was.
        let plain = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"type": "map", "route": {"to": {"name": "Ferry Building"}}}"#.utf8))
        guard case let .map(simple) = ReplyCards.card(plain) else { Issue.record("not a map"); return }
        #expect(simple.route?.via == nil && simple.route?.isTrip == false)
    }

    @Test func directionsGoThroughEveryStop() throws {
        var monterey = ReplyCard.Place(name: "Monterey")
        monterey.latitude = 36.6002
        monterey.longitude = -121.8947
        var bigSur = ReplyCard.Place(name: "Big Sur")
        bigSur.address = "Big Sur, CA"
        let route = ReplyCard.Route(from: .init(name: "San Francisco"), to: .init(name: "Los Angeles"), mode: .driving, via: [monterey, bigSur])
        let url = try #require(MapCard.directions(route) { place in
            place.latitude.flatMap { latitude in place.longitude.map { CLLocationCoordinate2D(latitude: latitude, longitude: $0) } }
        })
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host() == "maps.apple.com" && url.path() == "/directions")
        #expect(items.first { $0.name == "source" }?.value == "San Francisco")
        #expect(items.first { $0.name == "destination" }?.value == "Los Angeles")
        #expect(items.filter { $0.name == "waypoint" }.map(\.value) == ["36.600200,-121.894700", "Big Sur, CA"], "in order: its address (its name too, unless it says it), else where it is")
        #expect(items.first { $0.name == "mode" }?.value == "driving")
        let fromHere = ReplyCard.Route(from: nil, to: .init(name: "Los Angeles"), mode: .walking, via: [bigSur])
        #expect(MapCard.directions(fromHere) { _ in nil }.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }?
            .contains { $0.name == "source" } == false, "no start: from where the person is")
    }

    @Test func agentsAreToldAMapBlockIsDrawn() {
        #expect(VisualsNote.instruction.contains("```geojson"))
        #expect(!PushPlugin.isOlder(PushPlugin.version, than: "1.66.0"), "the plugin that knows trips (1.66.0) or later")
    }
}
