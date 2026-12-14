//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct AppSettingsTests {
    @Test("Encrypted room preview settings round trip independently of the Nitro default", arguments: [LinkPreviewMode.off, .apple, .homeserver])
    func encryptedLinkPreviewSetting(mode: LinkPreviewMode) {
        let store = VolatileUserDefaults()
        let settings = AppSettings(store: store)
        settings.encryptedRoomsLinkPreviewsMode = mode
        #expect(settings.encryptedRoomsLinkPreviewsMode == mode)
        #expect(AppSettings(store: store).encryptedRoomsLinkPreviewsMode == mode)
    }
    
    @Test("Migrating link previews preserves both an explicit opt-in and an explicit opt-out", arguments: [true, false])
    func linkPreviewMigration(enabled: Bool) {
        let store = VolatileUserDefaults()
        store["linkPreviewsEnabled"] = enabled
        let settings = AppSettings(store: store)
        settings.migrateLinkPreviewsSetting()
        #expect(settings.unencryptedRoomsLinkPreviewsEnabled == enabled)
        #expect(settings.encryptedRoomsLinkPreviewsMode == (enabled ? .apple : .off))
    }
    
    @Test("The default account provider respects the configured account-provider policy")
    func defaultAccountProvider() {
        let appSettings = AppSettings.volatile()
        #expect(appSettings.defaultAccountProvider == appSettings.accountProviders[0])
        
        appSettings.previousServers = ["example.com"]
        #expect(appSettings.defaultAccountProvider == .generic("example.com"))
        
        appSettings.override(allowOtherAccountProviders: false)
        #expect(appSettings.defaultAccountProvider == appSettings.accountProviders[0])
    }
    
    @Test("Nitro keeps SDK pausing and native threads enabled by default")
    func nitroDefaults() {
        let settings = AppSettings.volatile()
        #expect(settings.clientPausingAndResumingEnabled == NitroConfiguration.isEnabled)
        #expect(settings.threadsEnabled == NitroConfiguration.isEnabled)
    }
}

// MARK: - Helpers

private extension AppSettings {
    func override(allowOtherAccountProviders: Bool) {
        override(accountProviders: accountProviders,
                 allowOtherAccountProviders: allowOtherAccountProviders,
                 hideBrandChrome: hideBrandChrome,
                 pushGatewayBaseURL: pushGatewayBaseURL,
                 oAuthRedirectURL: oAuthRedirectURL,
                 oAuthClientURIPath: oAuthClientURIPath,
                 websiteURL: websiteURL,
                 logoURL: logoURL,
                 copyrightURL: copyrightURL,
                 acceptableUseURL: acceptableUseURL,
                 privacyURL: privacyURL,
                 encryptionURL: encryptionURL,
                 deviceVerificationURL: deviceVerificationURL,
                 chatBackupDetailsURL: chatBackupDetailsURL,
                 identityPinningViolationDetailsURL: identityPinningViolationDetailsURL,
                 historySharingDetailsURL: historySharingDetailsURL,
                 elementWebHosts: elementWebHosts,
                 accountProvisioningHost: accountProvisioningHost,
                 defaultPermalinkType: defaultPermalinkType,
                 bugReportApplicationID: bugReportApplicationID,
                 analyticsTermsURL: analyticsTermsURL,
                 bundledMapTilerConfiguration: bundledMapTilerConfiguration)
    }
}
