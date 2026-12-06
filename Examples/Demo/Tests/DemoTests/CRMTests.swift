import Demo
import InertiaTesting
import Testing
import VaporTesting

@Suite struct CRMTests {
    @Test func contactPreviewDoesNotPersistButSubmissionRedirectsToSavedContact() async throws {
        try await withDemo { app in
            let headers = try await login(app)
            let client = try app.testing()
            let input = ["first_name": "Editorial", "last_name": "Preview"]
            var preview = headers
            preview.add(name: "Precognition", value: "true")
            let checked = try await client.sendRequest(.POST, "/contacts", headers: preview) {
                try $0.content.encode(input)
            }
            #expect(checked.status == .noContent)
            #expect(checked.headers.first(name: "Precognition-Success") == "true")
            let search = try await client.sendRequest(.GET, "/contacts?search=Editorial", headers: headers)
            search.assertInertia { $0.component("Contacts/Index").has("contacts.data", count: 0) }

            let saved = try await client.sendRequest(.POST, "/contacts", headers: headers) {
                try $0.content.encode(input)
            }
            let path = try #require(saved.headers.first(name: .location))
            let detail = try await client.sendRequest(.GET, path, headers: headers)
            detail.assertInertia {
                $0.component("Contacts/Show").where("contact.first_name", "Editorial").missing("notes")
                    .flash("message", "Contact created.")
            }
        }
    }

    @Test func seededOrganizationAndItsContactsAreEditableAndNotesReloadIndependently() async throws {
        try await withDemo { app in
            let headers = try await login(app)
            let client = try app.testing()
            let organizations = try await client.sendRequest(.GET, "/organizations?search=Acme", headers: headers)
            let page = try AssertableInertia(organizations)
            page.component("Organizations/Index").has("organizations.data", count: 1)
                .where("organizations.data.0.name", "Acme Corp")
            let organizationID = try page.decode(Int.self, at: "props.organizations.data.0.id")
            let orgPath = "/organizations/\(organizationID)"
            let renamed = try await client.sendRequest(.PATCH, orgPath, headers: headers) {
                try $0.content.encode(["name": "Acme Cooperative"])
            }
            #expect(renamed.status == .seeOther)
            let organization = try await client.sendRequest(.GET, orgPath, headers: headers)
            let detail = try AssertableInertia(organization)
            detail.component("Organizations/Show").where("organization.name", "Acme Cooperative")
                .where("contacts.data.0.first_name", "Alice").mergeProps(["contacts.data"])
            let contactID = try detail.decode(Int.self, at: "props.contacts.data.0.id")
            let contactPath = "/contacts/\(contactID)"
            let note = try await client.sendRequest(.POST, contactPath + "/notes", headers: headers) {
                try $0.content.encode(["body": "Call next Tuesday"])
            }
            #expect(note.headers.first(name: .location) == contactPath)
            var partial = headers
            partial.add(name: "X-Inertia-Partial-Component", value: "Contacts/Show")
            partial.add(name: "X-Inertia-Partial-Data", value: "notes")
            let refreshed = try await client.sendRequest(.GET, contactPath, headers: partial)
            refreshed.assertInertia {
                $0.where("notes.0.body", "Call next Tuesday").where("notes.0.user.email", "test@example.com")
                    .missing("contact").flash("message", "Note added.")
            }
        }
    }

    @Test func logoutRevokesAccessToTheSeededDashboard() async throws {
        try await withDemo { app in
            let headers = try await login(app)
            let client = try app.testing()
            let dashboard = try await client.sendRequest(.GET, "/dashboard", headers: headers)
            dashboard.assertInertia {
                $0.component("Crm/Dashboard").where("auth.user.email", "test@example.com")
                    .has("recentActivity").missing("totalContacts")
            }
            let signedOut = try await client.sendRequest(.POST, "/logout", headers: headers)
            #expect(signedOut.headers.first(name: .location) == "/login")
            let newCookie = try #require(signedOut.headers.setCookie?["vapor-session"]?.string)
            let guest: HTTPHeaders = ["Cookie": "vapor-session=\(newCookie)", "X-Inertia": "true"]
            let loginPage = try await client.sendRequest(.GET, "/login", headers: guest)
            loginPage.assertInertia { $0.component("Auth/Login").clearHistory() }
            let revisit = try await client.sendRequest(.GET, "/login", headers: guest)
            revisit.assertInertia { $0.clearHistory(false) }
            let protected = try await client.sendRequest(.GET, "/dashboard", headers: headers)
            #expect(protected.headers.first(name: .location) == "/login")
        }
    }
}
