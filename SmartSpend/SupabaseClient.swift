import Foundation

struct SupabaseConfig: Sendable {
    let url: URL
    let anonKey: String

    static func fromBundle() throws -> SupabaseConfig {
        guard let rawURL = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
              let url = URL(string: rawURL),
              let key = Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String,
              !key.isEmpty else {
            throw SmartSpendError.configuration
        }
        return SupabaseConfig(url: url, anonKey: key)
    }
}

struct SupabaseSessionResponse: Codable, Sendable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int64?
    let user: SupabaseUserDTO

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

private struct OtpRequest: Codable, Sendable {
    let email: String
    let createUser: Bool

    enum CodingKeys: String, CodingKey {
        case email
        case createUser = "create_user"
    }
}

private struct VerifyOtpRequest: Codable, Sendable {
    let email: String
    let token: String
    let type: String
}

private struct InviteEmailRequest: Codable, Sendable {
    let familyId: String
    let familyName: String
    let email: String
    let role: String

    enum CodingKeys: String, CodingKey {
        case familyId = "family_id"
        case familyName = "family_name"
        case email
        case role
    }
}

private struct InviteAcceptedPatch: Codable, Sendable {
    let accepted: Bool
}

struct SupabaseUserDTO: Codable, Sendable {
    let id: String
    let email: String?
}

struct SupabaseFamilyDTO: Codable, Sendable {
    let id: String
    let name: String
    let ownerUserId: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case ownerUserId = "owner_user_id"
    }
}

struct SupabaseFamilyMemberDTO: Codable, Sendable {
    let familyId: String
    let userId: String
    let email: String
    let role: String
    let active: Bool

    enum CodingKeys: String, CodingKey {
        case familyId = "family_id"
        case userId = "user_id"
        case email
        case role
        case active
    }
}

struct SupabaseFamilyInviteDTO: Codable, Sendable {
    let familyId: String
    let email: String
    let role: String
    let invitedBy: String
    let accepted: Bool

    enum CodingKeys: String, CodingKey {
        case familyId = "family_id"
        case email
        case role
        case invitedBy = "invited_by"
        case accepted
    }
}

struct SupabaseExpenseDTO: Codable, Sendable {
    let id: String
    let familyId: String
    let amountMinor: Int64
    let currency: String
    let expenseDate: String
    let categoryId: String
    let accountId: String
    let merchant: String
    let notes: String
    let updatedAtMs: Int64
    let updatedBy: String
    let version: Int
    let tombstone: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case familyId = "family_id"
        case amountMinor = "amount_minor"
        case currency
        case expenseDate = "expense_date"
        case categoryId = "category_id"
        case accountId = "account_id"
        case merchant
        case notes
        case updatedAtMs = "updated_at_ms"
        case updatedBy = "updated_by"
        case version
        case tombstone
    }
}

final class SupabaseClient: @unchecked Sendable {
    private let config: SupabaseConfig
    private let session: URLSession

    init(config: SupabaseConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    func requestOtp(email: String) async throws {
        try await send(path: "/auth/v1/otp", method: "POST", body: OtpRequest(email: email, createUser: true))
    }

    func verifyOtp(email: String, token: String) async throws -> Session {
        var firstError: Error?
        for type in ["email", "invite", "magiclink", "recovery", "signup"] {
            do {
                let response: SupabaseSessionResponse = try await send(
                    path: "/auth/v1/verify",
                    method: "POST",
                    body: VerifyOtpRequest(email: email, token: token, type: type)
                )
                let expiry = Int64(Date().timeIntervalSince1970 * 1000) + ((response.expiresIn ?? 3600) * 1000)
                return Session(
                    accessToken: response.accessToken,
                    refreshToken: response.refreshToken,
                    expiresAtMs: expiry,
                    user: UserProfile(
                        id: response.user.id,
                        email: response.user.email ?? email,
                        displayName: (response.user.email ?? email).components(separatedBy: "@").first ?? "SmartSpend user"
                    )
                )
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        throw firstError ?? SmartSpendError.network("Could not verify the OTP.")
    }

    func families(token: String) async throws -> [SupabaseFamilyDTO] {
        try await send(path: "/rest/v1/smartspend_families?select=*", method: "GET", bearerToken: token)
    }

    func members(familyId: String, token: String) async throws -> [SupabaseFamilyMemberDTO] {
        try await send(path: "/rest/v1/smartspend_family_members?family_id=eq.\(familyId.urlEscaped)&select=*", method: "GET", bearerToken: token)
    }

    func invites(email: String, token: String) async throws -> [SupabaseFamilyInviteDTO] {
        try await send(path: "/rest/v1/smartspend_family_invites?email=eq.\(email.urlEscaped)&accepted=eq.false&select=*", method: "GET", bearerToken: token)
    }

    func createFamily(_ family: Family, token: String) async throws {
        let dto = SupabaseFamilyDTO(id: family.id, name: family.name, ownerUserId: family.ownerUserId)
        try await send(path: "/rest/v1/smartspend_families?on_conflict=id", method: "POST", bearerToken: token, prefer: "resolution=merge-duplicates,return=minimal", body: [dto])
    }

    func upsertMembers(_ members: [SupabaseFamilyMemberDTO], token: String) async throws {
        try await send(path: "/rest/v1/smartspend_family_members?on_conflict=family_id,user_id", method: "POST", bearerToken: token, prefer: "resolution=merge-duplicates,return=minimal", body: members)
    }

    func upsertInvite(_ invite: SupabaseFamilyInviteDTO, token: String) async throws {
        try await send(path: "/rest/v1/smartspend_family_invites?on_conflict=family_id,email", method: "POST", bearerToken: token, prefer: "resolution=merge-duplicates,return=minimal", body: [invite])
    }

    func sendInviteEmail(familyId: String, familyName: String, email: String, role: MemberRole, token: String) async throws {
        try await send(
            path: "/functions/v1/send-family-invite",
            method: "POST",
            bearerToken: token,
            body: InviteEmailRequest(familyId: familyId, familyName: familyName, email: email, role: role.rawValue)
        )
    }

    func markInviteAccepted(familyId: String, email: String, token: String) async throws {
        try await send(
            path: "/rest/v1/smartspend_family_invites?family_id=eq.\(familyId.urlEscaped)&email=eq.\(email.urlEscaped)",
            method: "PATCH",
            bearerToken: token,
            prefer: "return=minimal",
            body: InviteAcceptedPatch(accepted: true)
        )
    }

    func expenses(familyId: String, token: String) async throws -> [SupabaseExpenseDTO] {
        try await send(path: "/rest/v1/smartspend_expenses?family_id=eq.\(familyId.urlEscaped)&select=*", method: "GET", bearerToken: token)
    }

    func upsertExpenses(_ expenses: [SupabaseExpenseDTO], token: String) async throws -> [SupabaseExpenseDTO] {
        try await send(path: "/rest/v1/smartspend_expenses?on_conflict=id", method: "POST", bearerToken: token, prefer: "resolution=merge-duplicates,return=representation", body: expenses)
    }

    @discardableResult
    private func send(path: String, method: String, bearerToken: String? = nil, prefer: String? = nil, body: Encodable? = nil) async throws -> Data {
        let request = try request(path: path, method: method, bearerToken: bearerToken, prefer: prefer, body: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SmartSpendError.network("Supabase did not return a valid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw SmartSpendError.network("Supabase returned \(http.statusCode): \(message)")
        }
        return data
    }

    private func send<T: Decodable>(path: String, method: String, bearerToken: String? = nil, prefer: String? = nil, body: Encodable? = nil) async throws -> T {
        let data = try await send(path: path, method: method, bearerToken: bearerToken, prefer: prefer, body: body)
        if data.isEmpty, T.self == EmptyResponse.self {
            return EmptyResponse() as! T
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func request(path: String, method: String, bearerToken: String?, prefer: String?, body: Encodable?) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: config.url) else {
            throw SmartSpendError.network("Invalid Supabase URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        if let prefer {
            request.setValue(prefer, forHTTPHeaderField: "Prefer")
        }
        if let body {
            request.httpBody = try encodeBody(body)
        }
        return request
    }

    private func encodeBody(_ body: Encodable) throws -> Data {
        return try JSONEncoder().encode(AnyEncodable(body))
    }
}

private struct EmptyResponse: Decodable, Sendable {}

private struct AnyEncodable: Encodable, @unchecked Sendable {
    private let encode: (Encoder) throws -> Void

    init(_ wrapped: Encodable) {
        encode = wrapped.encode
    }

    func encode(to encoder: Encoder) throws {
        try encode(encoder)
    }
}

private extension String {
    var urlEscaped: String {
        addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? self
    }
}
