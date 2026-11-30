import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

enum Power {
    enum AssertionType: String {
        // PreventSystemSleep is ignored on battery, so `on` mode would not hold off idle sleep there.
        case system = "PreventUserIdleSystemSleep"
        case display = "PreventUserIdleDisplaySleep"
    }

    static func snapshot() throws -> Snapshot {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            throw AwakeError("read power sources")
        }
        guard let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else {
            throw AwakeError("read active power source")
        }
        let rootDomain = try findRootDomain()
        defer { IOObjectRelease(rootDomain) }

        return try Snapshot(
            onAC: CFEqual(source, kIOPSACPowerValue as CFString),
            lidClosed: boolProperty("AppleClamshellState", on: rootDomain),
            externalDisplay: externalDisplayConnected(),
            batteryPercent: batteryPercent(from: info),
            sleepDisabled: boolProperty("SleepDisabled", on: rootDomain),
            lidCausesSleep: boolProperty("AppleClamshellCausesSleep", on: rootDomain)
        )
    }

    /// Uses the kernel's clamshell sleep control rather than `pmset disablesleep`: it lives in
    /// kernel memory, so a reboot clears it, and it leaves low-battery and manual sleep working.
    static func setLidSleepDisabled(_ disabled: Bool) throws {
        let rootDomain = try findRootDomain()
        defer { IOObjectRelease(rootDomain) }
        var connect: io_connect_t = 0
        let opened = IOServiceOpen(rootDomain, mach_task_self_, 0, &connect)
        guard opened == KERN_SUCCESS else {
            throw AwakeError("open IOPMrootDomain: IOKit error \(hex(opened))")
        }
        defer { IOServiceClose(connect) }
        var input: UInt64 = disabled ? 1 : 0
        let result = IOConnectCallScalarMethod(connect, UInt32(kPMSetClamshellSleepState), &input, 1, nil, nil)
        guard result == kIOReturnSuccess else {
            throw AwakeError("set clamshell sleep state to \(input): IOKit error \(hex(result))")
        }
    }

    private static func findRootDomain() throws -> io_service_t {
        guard let matching = IOServiceMatching("IOPMrootDomain") else {
            throw AwakeError("create IOPMrootDomain matching dictionary")
        }
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard rootDomain != IO_OBJECT_NULL else {
            throw AwakeError("find IOPMrootDomain")
        }
        return rootDomain
    }

    /// External display pipes exist whether or not a display is attached; only an attached
    /// one has DisplayAttributes. Returns nil when no display pipes are found.
    private static func externalDisplayConnected() -> Bool? {
        guard let matching = IOServiceMatching("IOMobileFramebufferShim") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var found = false
        var connected = false
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            found = true
            if property("external", on: service).map({ CFEqual($0, kCFBooleanTrue) }) == true,
               property("DisplayAttributes", on: service) != nil {
                connected = true
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return found ? connected : nil
    }

    private static func batteryPercent(from info: CFTypeRef) -> Int? {
        guard let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            return description[kIOPSCurrentCapacityKey] as? Int
        }
        return nil
    }

    private static func property(_ key: String, on service: io_service_t) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func boolProperty(_ key: String, on service: io_service_t) throws -> Bool? {
        guard let value = property(key, on: service) else { return nil }
        guard CFGetTypeID(value) == CFBooleanGetTypeID() else {
            throw AwakeError("IOPMrootDomain property \(key) is not a boolean")
        }
        return CFEqual(value, kCFBooleanTrue)
    }

    static func acquireAssertion(_ type: AssertionType) throws -> IOPMAssertionID {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type.rawValue as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "ac-awake" as CFString,
            &id
        )
        try check(result, operation: "acquire", type: type)
        return id
    }

    static func releaseAssertion(_ id: IOPMAssertionID, type: AssertionType) throws {
        try check(IOPMAssertionRelease(id), operation: "release", type: type)
    }

    private static func check(_ result: IOReturn, operation: String, type: AssertionType) throws {
        guard result == kIOReturnSuccess else {
            throw AwakeError("\(operation) \(type.rawValue) assertion: IOKit error \(hex(result))")
        }
    }

    private static func hex(_ result: Int32) -> String {
        String(format: "0x%08x", UInt32(bitPattern: result))
    }
}
