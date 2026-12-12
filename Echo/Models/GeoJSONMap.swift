import Foundation

/// A ```geojson block in a reply, drawn as a map (2026-12-11, item 3 of "what Claude draws that
/// Redde can't"). GitHub draws these blocks as maps, so an agent knows the format; Redde draws
/// them as its own map card (`MapCard`), from any agent, with no plugin: Claude Code too. Points
/// are pins (`properties.name`, `address`, `description`), lines and polygons are drawn on it,
/// and a point with no geometry but an address is looked up by it. A collection that says
/// `"route": "driving"` (or walking, transit, cycling) is a trip: its points are its stops, in
/// order, with the roads between them. Anything it can't draw stays a code block.
nonisolated enum GeoJSONMap {
    static let maxPlaces = 25
    static let maxShapes = 20
    static let maxPoints = 2_000

    static func map(_ code: String) -> ReplyCard.Map? {
        guard let data = code.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var places: [ReplyCard.Place] = []
        var shapes: [ReplyCard.MapShape] = []

        func add(feature properties: [String: Any], geometry: [String: Any]?) {
            let name = text(properties["name"] ?? properties["title"] ?? properties["label"])
            guard let geometry else {
                // No geometry: a place by its name and address, looked up on the phone.
                if let name, places.count < maxPlaces { places.append(place(name, properties, at: nil)) }
                return
            }
            let coordinates = geometry["coordinates"]
            switch geometry["type"] as? String {
            case "Point":
                if let at = point(coordinates), places.count < maxPlaces {
                    places.append(place(name ?? numbered(places.count), properties, at: at))
                }
            case "MultiPoint":
                for at in (coordinates as? [Any] ?? []).compactMap(point) where places.count < maxPlaces {
                    places.append(place(name ?? numbered(places.count), properties, at: at))
                }
            case "LineString":
                line(coordinates, name: name, kind: .line)
            case "MultiLineString":
                for part in coordinates as? [Any] ?? [] { line(part, name: name, kind: .line) }
            case "Polygon":
                line((coordinates as? [Any])?.first, name: name, kind: .area)   // its outer ring
            case "MultiPolygon":
                for polygon in coordinates as? [Any] ?? [] { line((polygon as? [Any])?.first, name: name, kind: .area) }
            case "GeometryCollection":
                for part in geometry["geometries"] as? [[String: Any]] ?? [] { add(feature: properties, geometry: part) }
            default:
                break
            }
        }

        func line(_ coordinates: Any?, name: String?, kind: ReplyCard.MapShape.Kind) {
            let points = (coordinates as? [Any] ?? []).prefix(maxPoints).compactMap(point)
            guard points.count >= 2, shapes.count < maxShapes else { return }
            shapes.append(.init(kind: kind, points: points.map { [$0.latitude, $0.longitude] }, name: name))
        }

        switch root["type"] as? String {
        case "FeatureCollection":
            for feature in root["features"] as? [[String: Any]] ?? [] {
                add(feature: feature["properties"] as? [String: Any] ?? [:], geometry: feature["geometry"] as? [String: Any])
            }
        case "Feature":
            add(feature: root["properties"] as? [String: Any] ?? [:], geometry: root["geometry"] as? [String: Any])
        case "Point", "MultiPoint", "LineString", "MultiLineString", "Polygon", "MultiPolygon", "GeometryCollection":
            add(feature: [:], geometry: root)
        default:
            return nil
        }
        guard !places.isEmpty || !shapes.isEmpty else { return nil }

        let title = text(root["title"] ?? root["name"] ?? (root["properties"] as? [String: Any])?["title"] ?? (root["properties"] as? [String: Any])?["name"])
        // A trip: its points are the stops, in order, and the roads between them are drawn.
        let said = (root["route"] ?? (root["properties"] as? [String: Any])?["route"])
        let mode = (said as? String).flatMap { ReplyCard.Route.Mode(rawValue: $0.lowercased()) } ?? ((said as? Bool) == true ? .driving : nil)
        if let mode, places.count >= 2 {
            let stops = Array(places.prefix(ReplyCards.maxStops + 2))
            let route = ReplyCard.Route(from: stops.first, to: stops[stops.count - 1], mode: mode,
                                        via: stops.count > 2 ? Array(stops[1 ..< stops.count - 1]) : nil)
            return .init(title: title, places: [], route: route, shapes: shapes.isEmpty ? nil : shapes)
        }
        return .init(title: title, places: places, route: nil, shapes: shapes.isEmpty ? nil : shapes)
    }

    /// A position, `[longitude, latitude]` as GeoJSON writes it.
    private static func point(_ value: Any?) -> (latitude: Double, longitude: Double)? {
        guard let pair = value as? [Any], pair.count >= 2,
              let longitude = (pair[0] as? NSNumber)?.doubleValue, let latitude = (pair[1] as? NSNumber)?.doubleValue,
              (-90 ... 90).contains(latitude), (-180 ... 180).contains(longitude) else { return nil }
        return (latitude, longitude)
    }

    private static func place(_ name: String, _ properties: [String: Any], at: (latitude: Double, longitude: Double)?) -> ReplyCard.Place {
        var place = ReplyCard.Place(name: String(name.prefix(120)))
        place.address = text(properties["address"])
        place.latitude = at?.latitude
        place.longitude = at?.longitude
        place.category = text(properties["category"] ?? properties["kind"])
        place.note = text(properties["description"] ?? properties["note"]).map { String($0.prefix(300)) }
        place.phone = text(properties["phone"])
        place.url = text(properties["url"] ?? properties["website"]).flatMap { URL(string: $0)?.scheme?.hasPrefix("http") == true ? $0 : nil }
        return place
    }

    /// A pin with no name of its own.
    private static func numbered(_ index: Int) -> String {
        String(localized: "Place \(index + 1)", comment: "A pin on a map the agent drew, with no name of its own: Place 1, Place 2")
    }

    private static func text(_ value: Any?) -> String? {
        guard let value else { return nil }
        let said = (value as? String) ?? (value as? NSNumber)?.stringValue
        return said?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}
