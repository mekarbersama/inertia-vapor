import Fluent
import Foundation
import Vapor

struct ContactForm: Decodable {
    private struct OrganizationID: Decodable {
        let id: Int?
        let valid: Bool

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                id = number
                valid = true
            } else if let text = try? container.decode(String.self) {
                id = Int(text)
                valid = text.isEmpty || id != nil
            } else {
                id = nil
                valid = false
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case first_name, last_name, email, phone, organization_id
    }

    private let submitted: Set<CodingKeys>
    private let first_name: String?
    private let last_name: String?
    private let email: String?
    private let phone: String?
    private let organization_id: OrganizationID?

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        submitted = Set(fields.allKeys)
        first_name = try fields.decodeIfPresent(String.self, forKey: .first_name)
        last_name = try fields.decodeIfPresent(String.self, forKey: .last_name)
        email = try fields.decodeIfPresent(String.self, forKey: .email)
        phone = try fields.decodeIfPresent(String.self, forKey: .phone)
        organization_id = try fields.decodeIfPresent(OrganizationID.self, forKey: .organization_id)
    }

    func errors(on database: any Database) async throws -> [String: String] {
        var errors: [String: String] = [:]
        for (key, label, value, required) in [
            ("first_name", "first name", first_name, true),
            ("last_name", "last name", last_name, true),
            ("email", "email", email, false),
            ("phone", "phone", phone, false),
        ] {
            let value = Self.trimmed(value)
            if required && value == nil {
                errors[key] = "The \(label) field is required."
            } else if let value, value.unicodeScalars.count > 255 {
                errors[key] = "The \(label) field must not be greater than 255 characters."
            }
        }
        if errors["email"] == nil, let email = Self.trimmed(email),
           Validator<String>.email.validate(email).isFailure {
            errors["email"] = "The email field must be a valid email address."
        }
        if organization_id?.valid == false {
            errors["organization_id"] = "The selected organization id is invalid."
        } else if let id = organization_id?.id, try await Organization.find(id, on: database) == nil {
            errors["organization_id"] = "The selected organization id is invalid."
        }
        return errors
    }

    func apply(to contact: Contact) {
        contact.firstName = Self.trimmed(first_name) ?? ""
        contact.lastName = Self.trimmed(last_name) ?? ""
        if submitted.contains(.email) { contact.email = Self.trimmed(email) }
        if submitted.contains(.phone) { contact.phone = Self.trimmed(phone) }
        if submitted.contains(.organization_id) { contact.$organization.id = organization_id?.id }
    }

    private static func trimmed(_ value: String?) -> String? {
        let value = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }
}
