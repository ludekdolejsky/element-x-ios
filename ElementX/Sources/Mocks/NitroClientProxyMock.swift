//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

final class NitroClientProxyMock: NitroClientProxyProtocol {
    struct Configuration {
        var homeserver = ""
        var userID = "@alice:example.org"
        var nitroTaskService: NitroTaskServiceProtocol = NitroTaskServiceMock()
    }
    
    var homeserver: String
    var userID: String
    var nitroTaskService: NitroTaskServiceProtocol
    var requestOpenIDTokenReturnValue: Result<NitroOpenIDToken, ClientProxyError> = .failure(.invalidResponse)
    var requestOpenIDTokenClosure: (() async -> Result<NitroOpenIDToken, ClientProxyError>)?
    private(set) var requestOpenIDTokenCallsCount = 0
    
    init(configuration: Configuration) {
        homeserver = configuration.homeserver
        userID = configuration.userID
        nitroTaskService = configuration.nitroTaskService
    }
    
    convenience init(homeserver: String = "", userID: String = "@alice:example.org",
                     nitroTaskService: NitroTaskServiceProtocol = NitroTaskServiceMock()) {
        self.init(configuration: .init(homeserver: homeserver, userID: userID, nitroTaskService: nitroTaskService))
    }
    
    func requestOpenIDToken() async -> Result<NitroOpenIDToken, ClientProxyError> {
        requestOpenIDTokenCallsCount += 1
        return await requestOpenIDTokenClosure?() ?? requestOpenIDTokenReturnValue
    }
}
