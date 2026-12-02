//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

protocol NitroClientProxyProtocol: AnyObject {
    var homeserver: String { get }
    var userID: String { get }
    var nitroTaskService: NitroTaskServiceProtocol { get }
    var nitroSketchDraftStore: NitroSketchDraftStore? { get }
    func requestOpenIDToken() async -> Result<NitroOpenIDToken, ClientProxyError>
}

extension ClientProxy: NitroClientProxyProtocol { }

extension NitroClientProxyProtocol {
    var nitroSketchDraftStore: NitroSketchDraftStore? {
        nil
    }
}

final class NitroClientAPI {
    private let client: ClientProtocol
    
    init(client: ClientProtocol) {
        self.client = client
    }
    
    func requestOpenIDToken() async -> Result<NitroOpenIDToken, ClientProxyError> {
        do {
            let token = try await client.requestOpenidToken()
            return .success(.init(accessToken: token.accessToken,
                                  tokenType: token.tokenType,
                                  matrixServerName: token.matrixServerName))
        } catch {
            MXLog.error("Failed requesting an OpenID token")
            return .failure(.sdkError(error))
        }
    }
}
