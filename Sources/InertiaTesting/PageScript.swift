import Foundation

/// Locate the v3 page script while skipping comments, quoted attributes and other raw-text elements.
func pageScript(in html: String) throws -> Data {
    let tag = #/(?s)<!--.*?(?:-->|\z)|<([a-zA-Z][\w:-]*)(?=[\s/>])((?:[^"'<>]|"[^"]*"|'[^']*')*)>/#
    let attribute = #/([^\s="'<>\/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+)))?/#
    var rest = html[...]

    while let match = rest.firstMatch(of: tag) {
        rest = rest[match.range.upperBound...]
        guard let name = match.output.1?.lowercased(), ["script", "style", "textarea", "title"].contains(name) else {
            continue
        }
        guard let end = rest.range(of: "</\(name)\\s*>", options: [.regularExpression, .caseInsensitive]) else {
            break
        }
        let content = rest[..<end.lowerBound]
        rest = rest[end.upperBound...]
        guard name == "script", let attributes = match.output.2 else { continue }
        var fields: [String: String] = [:]
        for attribute in attributes.matches(of: attribute) {
            let (_, name, doubleQuoted, singleQuoted, unquoted) = attribute.output
            let key = name.lowercased()
            if fields[key] == nil {
                fields[key] = String(doubleQuoted ?? singleQuoted ?? unquoted ?? "")
            }
        }
        if fields["data-page"] == "app" && fields["type"]?.lowercased() == "application/json" {
            return Data(content.utf8)
        }
    }
    throw PageInspectionError("Expected the Inertia Page Object script in the HTML response.")
}
