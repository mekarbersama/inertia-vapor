import Fluent
import Foundation
import Inertia
import Vapor

struct Forms: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let forms = routes.grouped("features", "forms")
        for (slug, page) in [
            ("use-form", "UseForm"), ("form-component", "FormComponent"),
            ("file-uploads", "FileUploads"), ("validation", "Validation"),
            ("precognition", "Precognition"), ("use-form-context", "UseFormContext"),
            ("dotted-keys", "DottedKeys"),
        ] {
            forms.inertia(PathComponent.constant(slug), component: "Features/Forms/" + page)
        }
        forms.post("use-form") { try await submitSimple($0, precognition: false) }
        forms.post("form-component") { try await submitSimple($0, precognition: true) }
        forms.on(.POST, "file-uploads", body: .collect(maxSize: "29mb"), use: upload)
        forms.post("validation", use: primary)
        forms.post("validation", "secondary", use: secondary)
        forms.post("precognition", use: account)
        forms.post("dotted-keys", use: dotted)
        forms.get("wayfinder", use: wayfinder)
        forms.get("optimistic-updates", use: optimistic)
        forms.post("optimistic-toggle", ":contact", use: toggleFavorite)
    }

    private struct Scalar: Decodable {
        let text: String?

        init(from decoder: any Decoder) throws {
            let data = try decoder.singleValueContainer()
            if let string = try? data.decode(String.self) { text = string }
            else if let number = try? data.decode(Int.self) { text = String(number) }
            else if let flag = try? data.decode(Bool.self) { text = flag ? "1" : "0" }
            else { text = nil }
        }
    }

    private func input(_ request: Request) throws -> [String: String] {
        try request.content.decode([String: Scalar].self).compactMapValues { $0.text }
    }

    private func validatedText(
        _ value: String?,
        label: String,
        required: Bool = true,
        minimum: Int? = nil,
        maximum: Int? = 255
    ) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return required ? "The \(label) field is required." : nil }
        if let minimum, trimmed.unicodeScalars.count < minimum {
            return "The \(label) field must be at least \(minimum) characters."
        }
        if let maximum, trimmed.unicodeScalars.count > maximum {
            return "The \(label) field must not be greater than \(maximum) characters."
        }
        return nil
    }

    private func validatedEmail(_ email: String?, label: String = "email") -> String? {
        if let problem = validatedText(email, label: label) { return problem }
        if let email, Validator<String>.email.validate(email).isFailure {
            return "The \(label) field must be a valid email address."
        }
        return nil
    }

    private func submitSimple(_ request: Request, precognition: Bool) async throws -> Response {
        let values = try input(request)
        var errors: [String: String] = [:]
        errors["name"] = validatedText(values["name"], label: "name")
        errors["email"] = validatedEmail(values["email"])
        errors["bio"] = validatedText(values["bio"], label: "bio", required: false, maximum: 1000)
        if let role = values["role"], !role.isEmpty {
            if !["developer", "designer", "manager", "other"].contains(role) {
                errors["role"] = "The selected role is invalid."
            }
        } else {
            errors["role"] = "The role field is required."
        }
        if let subscribe = values["subscribe"], !["0", "1"].contains(subscribe) {
            errors["subscribe"] = "The subscribe field must be true or false."
        }
        return try await submit(
            request,
            path: "/features/forms/" + (precognition ? "form-component" : "use-form"),
            errors: errors,
            message: "Form submitted successfully! Name: " + (values["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
            precognition: precognition
        )
    }

    private func primary(_ request: Request) async throws -> Response {
        let values = try input(request)
        var errors: [String: String] = [:]
        errors["name"] = validatedText(values["name"], label: "name")?.replacingOccurrences(
            of: "The name field is required.", with: "Please enter your full name."
        )
        errors["email"] = validatedEmail(values["email"])?.replacingOccurrences(
            of: "The email field is required.", with: "We need your email address."
        ).replacingOccurrences(
            of: "The email field must be a valid email address.", with: "That doesn't look like a valid email."
        )
        if let raw = values["age"], !raw.isEmpty {
            if let age = Int(raw) {
                if age < 18 { errors["age"] = "You must be at least 18 years old." }
                if age > 120 { errors["age"] = "Please enter a valid age." }
            } else { errors["age"] = "The age field must be an integer." }
        } else { errors["age"] = "Please enter your age." }

        if let website = values["website"], !website.isEmpty {
            errors["website"] = validatedText(website, label: "website", required: false)
            let url = URLComponents(string: website)
            if url?.host == nil || !["http", "https"].contains(url?.scheme?.lowercased() ?? "") {
                errors["website"] = "Please enter a valid URL (e.g., https://example.com)."
            }
        }
        return try await submit(request, path: "/features/forms/validation", errors: errors, message: "Primary form submitted successfully!")
    }

    private func secondary(_ request: Request) async throws -> Response {
        let values = try input(request)
        var errors: [String: String] = [:]
        errors["title"] = validatedText(values["title"], label: "title")
        errors["body"] = validatedText(values["body"], label: "body", minimum: 10, maximum: nil)
        return try await submit(
            request, path: "/features/forms/validation", errors: errors,
            message: "Secondary form submitted successfully!", errorBag: "secondaryForm"
        )
    }

    private func account(_ request: Request) async throws -> Response {
        let values = try input(request)
        let username = values["username"] ?? ""
        let password = values["password"] ?? ""
        var errors: [String: String] = [:]
        errors["username"] = validatedText(username, label: "username", minimum: 3, maximum: 20)
        if errors["username"] == nil, username.range(of: #"^[\p{L}\p{N}_-]+$"#, options: .regularExpression) == nil {
            errors["username"] = "The username field must only contain letters, numbers, dashes, and underscores."
        }
        errors["email"] = validatedEmail(values["email"])
        if password.isEmpty { errors["password"] = "The password field is required." }
        else if password.unicodeScalars.count < 8 { errors["password"] = "The password field must be at least 8 characters." }
        if let confirmation = values["password_confirmation"], !confirmation.isEmpty {
            if confirmation != password {
                errors["password_confirmation"] = "The password confirmation field must match password."
            }
        } else {
            errors["password_confirmation"] = "The password confirmation field is required."
        }
        return try await submit(
            request, path: "/features/forms/precognition", errors: errors,
            message: "Account created for \(username)!", precognition: true
        )
    }

    private struct Dotted: Codable, Sendable {
        struct User: Codable, Sendable { let name: String?; let email: String? }
        struct Address: Codable, Sendable { let street: String?; let city: String? }
        let user: User?
        let address: Address?
        let tags: [String?]?
    }

    private func dotted(_ request: Request) async throws -> Response {
        let form = try request.content.decode(Dotted.self)
        var errors: [String: String] = [:]
        errors["user.name"] = validatedText(form.user?.name, label: "name")
        errors["user.email"] = validatedEmail(form.user?.email)
        errors["address.street"] = validatedText(form.address?.street, label: "street")
        errors["address.city"] = validatedText(form.address?.city, label: "city")
        for (index, tag) in (form.tags ?? []).enumerated() {
            errors["tags.\(index)"] = validatedText(tag, label: "tags.\(index)", required: false, maximum: 50)
        }
        if errors.isEmpty {
            try request.inertia.flash("parsedData", form)
        }
        return try await submit(request, path: "/features/forms/dotted-keys", errors: errors, message: "Form submitted successfully!")
    }

    private func upload(_ request: Request) async throws -> Response {
        struct Upload: Decodable {
            let photo: File?
            let invalidPhoto: Bool
            let files: [File]?

            init(from decoder: any Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                if let file = try? fields.decode(File.self, forKey: .photo) {
                    photo = file
                    invalidPhoto = false
                } else {
                    photo = nil
                    invalidPhoto = !(try fields.decodeIfPresent(String.self, forKey: .photo) ?? "").isEmpty
                }
                files = try fields.decodeIfPresent([File].self, forKey: .files)
            }

            private enum CodingKeys: String, CodingKey { case photo, files }
        }

        let form = try request.content.decode(Upload.self)
        let files = form.files ?? []
        var errors: [String: String] = [:]
        if form.invalidPhoto { errors["photo"] = "The photo field must be an image." }
        if let photo = form.photo {
            if photo.data.readableBytes > 2_048 * 1024 { errors["photo"] = "The photo field must not be greater than 2048 kilobytes." }
            else if !isImage(photo) { errors["photo"] = "The photo field must be an image." }
        }
        if files.count > 5 { errors["files"] = "The files field must not have more than 5 items." }
        for (index, file) in files.enumerated() where file.data.readableBytes > 5_120 * 1024 {
            errors["files.\(index)"] = "The files.\(index) field must not be greater than 5120 kilobytes."
        }
        let count = files.count + (form.photo == nil ? 0 : 1)
        return try await submit(
            request, path: "/features/forms/file-uploads", errors: errors,
            message: "Uploaded \(count) file(s) successfully!"
        )
    }

    private func isImage(_ file: File) -> Bool {
        let bytes = Array(file.data.readableBytesView.prefix(12))
        return bytes.starts(with: [0xff, 0xd8, 0xff]) || bytes.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
            || bytes.starts(with: "GIF87a".utf8) || bytes.starts(with: "GIF89a".utf8)
            || bytes.starts(with: "BM".utf8)
            || (bytes.starts(with: "RIFF".utf8) && bytes.dropFirst(8).starts(with: "WEBP".utf8))
    }

    private func wayfinder(_ request: Request) async throws -> InertiaResponse {
        guard let contact = try await Contact.query(on: request.db).with(\.$organization).sort(\.$id).first() else {
            throw Abort(.notFound)
        }
        return request.inertia.render("Features/Forms/Wayfinder", props: ["sampleContact": .value(try contact.summary())])
    }

    private func optimistic(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/Forms/OptimisticUpdates", props: [
            "contacts": .lazy { request in
                try await Contact.query(on: request.db).with(\.$organization).sort(\.$createdAt, .descending)
                    .sort(\.$id, .descending).limit(10).all().map { try $0.summary() }
            },
        ])
    }

    private func toggleFavorite(_ request: Request) async throws -> Response {
        guard let id = request.parameters.get("contact", as: Int.self) else { throw Abort(.notFound) }
        try await Task.sleep(for: .seconds(1))
        let raw = (try? input(request))?["simulate_error"] ?? ""
        let path = "/features/forms/optimistic-updates"
        if ["1", "true", "yes", "on"].contains(raw.lowercased()) {
            return try await submit(
                request, path: path,
                errors: ["contact": "Simulated validation error for optimistic update rollback demo."], message: ""
            )
        }
        let favorite = try await Contact.toggleFavorite(id, on: request.db)
        return try await submit(request, path: path, errors: [:], message: favorite ? "Added to favorites." : "Removed from favorites.")
    }

    private func submit(
        _ request: Request,
        path: String,
        errors: [String: String],
        message: String,
        precognition: Bool = false,
        errorBag: String? = nil
    ) async throws -> Response {
        if precognition, request.headers.first(name: "Precognition") == "true" {
            try await request.inertia.validate { _ in errors }
        }
        if errors.isEmpty {
            try request.inertia.flash("message", message)
        } else {
            try request.inertia.withErrors(errors, bag: errorBag)
        }
        let response = request.inertia.redirectBack(fallback: path)
        if precognition { response.headers.add(name: .vary, value: "Precognition") }
        return response
    }
}
