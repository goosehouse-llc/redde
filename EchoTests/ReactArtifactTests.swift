import Foundation
import PDFKit
import Testing
@testable import Echo

/// React components in replies, drawn live as Claude's artifacts are (2026-12-11), and what
/// they save.
struct ReactArtifactTests {
    private let counter = """
    import React, { useState } from 'react';
    import { Card } from '@/components/ui/card';
    import { Plus } from 'lucide-react';
    export default function Habits() { const [n, setN] = useState(0); return <Card><Plus />{n}</Card>; }
    """

    @Test func aComponentThatStandsAloneIsDrawn() {
        #expect(ReactArtifact.isDrawable(language: "jsx", code: counter))
        #expect(ReactArtifact.isDrawable(language: "TSX", code: "const App = (): JSX.Element => <div>Hi</div>;"), "an App with no export, as Claude writes them")
        #expect(ReactArtifact.isDrawable(language: "tsx", code: "import { LineChart } from 'recharts';\nimport _ from 'lodash';\nimport * as d3 from 'd3-scale';\nexport default () => <LineChart />;"))
        #expect(DesignDoc.opensDrawn(language: "jsx", code: counter) == true)
    }

    @Test func codeFromSomeonesProjectStaysCode() {
        let project = "import { useAuth } from '../hooks/useAuth';\nexport default function Login() { return <form /> }"
        #expect(!ReactArtifact.isDrawable(language: "jsx", code: project), "it imports a file Redde hasn't got")
        #expect(!ReactArtifact.isDrawable(language: "tsx", code: "import axios from 'axios';\nexport default function A() { return <div/> }"))
        #expect(!ReactArtifact.isDrawable(language: "jsx", code: "function Button() { return <button/> }"), "nothing to show: no default export, no App")
        #expect(!ReactArtifact.isDrawable(language: "tsx", code: "export default function add(a: number, b: number) { return a + b }"), "no JSX")
        #expect(!ReactArtifact.isDrawable(language: "js", code: counter), "plain JavaScript is code")
        #expect(DesignDoc.opensDrawn(language: "jsx", code: "export const x = 1") == nil)
    }

    @Test func whatAComponentImports() {
        #expect(ReactArtifact.imports(counter) == ["react", "@/components/ui/card", "lucide-react"])
        #expect(ReactArtifact.imports("import './styles.css';\nconst Papa = require('papaparse');") == ["./styles.css", "papaparse"])
    }

    @Test func savedDataFollowsTheComponentsName() {
        // A new version of the same component finds what the last one saved.
        #expect(ReactArtifact.storageSpace(counter) == "name-Habits")
        #expect(ReactArtifact.storageSpace(counter + "\n// now with streaks") == "name-Habits")
        // A name that says nothing goes by the source.
        let app = "export default function App() { return <div/> }"
        #expect(ReactArtifact.storageSpace(app).hasPrefix("source-"))
        #expect(ReactArtifact.storageSpace(app) != ReactArtifact.storageSpace(app + " "))
        #expect(ArtifactStorage.safe(ReactArtifact.storageSpace(app)) != nil)
    }

    @Test func thePageHoldsTheSourceSafely() {
        let page = ReactArtifact.page(code: "export default () => <p>{'</script><script>alert(1)</script>'}</p>")
        #expect(!page.contains("</script><script>alert"), "the source can't end the script it sits in")
        #expect(page.contains("redde-web://assets/artifacts/artifact.js"))
        #expect(DesignDoc.page(language: "tsx", code: counter).contains("artifact-source"))
        #expect(DesignDoc.sealed.contains("script-src 'unsafe-inline' redde-web:"), "only the app's own libraries load")
    }

    @MainActor @Test func storageKeepsWhatAPageSaves() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "artifact-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = ArtifactStorage(folder: folder)
        func call(_ fields: [String: Any]) -> Any { storage.answer(fields.merging(["space": "name-Habits"]) { a, _ in a }) }

        #expect(call(["op": "get", "key": "streak"]) is NSNull, "a key never set is null")
        let set = call(["op": "set", "key": "streak", "value": "4"]) as? [String: Any]
        #expect(set?["value"] as? String == "4")
        #expect((call(["op": "get", "key": "streak"]) as? [String: Any])?["value"] as? String == "4")
        _ = call(["op": "set", "key": "streak-best", "value": "9"])
        _ = call(["op": "set", "key": "streak", "value": "shared", "shared": true])
        #expect((call(["op": "list", "prefix": "streak"]) as? [String: Any])?["keys"] as? [String] == ["streak", "streak-best"])
        #expect((call(["op": "list", "shared": true]) as? [String: Any])?["keys"] as? [String] == ["streak"], "shared data is kept apart")

        // Kept on disk: a fresh start finds it.
        let again = ArtifactStorage(folder: folder)
        #expect((again.answer(["op": "get", "space": "name-Habits", "key": "streak"]) as? [String: Any])?["value"] as? String == "4")
        #expect(again.answer(["op": "get", "space": "name-Other", "key": "streak"]) is NSNull, "another component sees none of it")

        #expect((call(["op": "delete", "key": "streak"]) as? [String: Any])?["deleted"] as? Bool == true)
        #expect(call(["op": "get", "key": "streak"]) is NSNull)
    }

    @MainActor @Test func storageRefusesWhatItShouldnt() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "artifact-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = ArtifactStorage(folder: folder)
        func error(_ fields: [String: Any]) -> String? { (storage.answer(fields) as? [String: Any])?["error"] as? String }
        #expect(error(["op": "get", "space": "../../Preferences", "key": "x"]) != nil, "a space can't reach outside its folder")
        #expect(error(["op": "set", "space": "name-A", "key": "a/b", "value": "x"]) != nil)
        #expect(error(["op": "set", "space": "name-A", "key": String(repeating: "k", count: 201), "value": "x"]) != nil)
        #expect(error(["op": "set", "space": "name-A", "key": "big", "value": String(repeating: "x", count: ArtifactStorage.valueLimit + 1)]) != nil)
        #expect(error(["op": "drop", "space": "name-A"]) != nil)
    }
}

/// Save as Picture and PDF wait for a React component to draw (it loads its libraries first).
@MainActor
struct ReactArtifactExportTests {
    @Test func aComponentIsDrawnBeforeItIsSaved() async throws {
        let code = """
        import { Card, CardHeader, CardTitle, CardContent } from '@/components/ui/card';
        export default function SavedCard() {
          return <Card><CardHeader><CardTitle>Grocery budget</CardTitle></CardHeader><CardContent>Spent 42 of 120</CardContent></Card>;
        }
        """
        let pdf = try await DesignExport.pdf([DesignDoc.page(language: "jsx", code: code)])
        let text = PDFDocument(data: pdf).flatMap(\.string) ?? ""
        #expect(text.contains("Grocery budget"), "the export caught the page before React drew it: \(text)")
        #expect(text.contains("Spent 42 of 120"))
    }

    @Test func aComponentThatFailsSaysSo() async throws {
        let pdf = try await DesignExport.pdf([DesignDoc.page(language: "jsx", code: "export default function Broken() { return <div>{undefinedThing.name}</div>; }")])
        #expect((PDFDocument(data: pdf).flatMap(\.string) ?? "").contains("This stopped"), "an error shows in the page, not a blank card")
    }
}
