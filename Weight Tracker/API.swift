//
//  API.swift
//  Weight Tracker
//
//  Created by Shivansh Goel on 19/1/26.
//
import Foundation
import Combine

struct WeightRow: Codable, Identifiable {
    let id: Int
    let entry_date: String
    let weight: Double
}

private struct RegisterReq: Codable {
    let email: String
    let password: String
}

private struct TokenResp: Codable {
    let access_token: String
    let token_type: String?
}

private struct UpsertWeightReq: Codable {
    let entry_date: String
    let weight: Double
}

final class API: ObservableObject {
    @Published var token: String? = UserDefaults.standard.string(forKey: "token")

    // Simulator: works. Real iPhone: we will change later.
    let baseURL = "http://127.0.0.1:8000"

    func saveToken(_ t: String) {
        token = t
        UserDefaults.standard.set(t, forKey: "token")
    }

    func logout() {
        token = nil
        UserDefaults.standard.removeObject(forKey: "token")
    }

    func register(email: String, password: String) async throws {
        var req = URLRequest(url: URL(string: "\(baseURL)/auth/register")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(RegisterReq(email: email, password: password))

        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let r = resp as? HTTPURLResponse, (200...299).contains(r.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    func login(email: String, password: String) async throws {
        var req = URLRequest(url: URL(string: "\(baseURL)/auth/login")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body =
            "username=\(email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")" +
            "&password=\(password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
        req.httpBody = body.data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let r = resp as? HTTPURLResponse, (200...299).contains(r.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }

        let t = try JSONDecoder().decode(TokenResp.self, from: data).access_token
        saveToken(t)
    }

    func fetchWeights() async throws -> [WeightRow] {
        guard let token else { throw URLError(.userAuthenticationRequired) }

        var req = URLRequest(url: URL(string: "\(baseURL)/weights")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let r = resp as? HTTPURLResponse, (200...299).contains(r.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode([WeightRow].self, from: data)
    }

    func upsertWeight(date: String, weight: Double) async throws -> WeightRow {
        guard let token else { throw URLError(.userAuthenticationRequired) }

        var req = URLRequest(url: URL(string: "\(baseURL)/weights")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(UpsertWeightReq(entry_date: date, weight: weight))

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let r = resp as? HTTPURLResponse, (200...299).contains(r.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(WeightRow.self, from: data)
    }
}
