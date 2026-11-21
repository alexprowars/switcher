import ServiceManagement

@MainActor
struct LoginItemService {
    private var service: SMAppService { .mainApp }

    var status: SMAppService.Status { service.status }

    func setEnabled(_ enabled: Bool) throws {
        switch (enabled, status) {
        case (true, .enabled), (true, .requiresApproval), (false, .notRegistered):
            return
        case (true, _):
            try service.register()
        case (false, _):
            try service.unregister()
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
