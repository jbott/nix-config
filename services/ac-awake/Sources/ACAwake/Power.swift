import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

enum Power {
    enum AssertionType: String {
        case system = "PreventSystemSleep"
        case display = "PreventUserIdleDisplaySleep"
    }

    static func snapshot() throws -> Snapshot {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            throw AwakeError("read power sources")
        }
        guard let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else {
            throw AwakeError("read active power source")
        }
        guard let matching = IOServiceMatching("IOPMrootDomain") else {
            throw AwakeError("create IOPMrootDomain matching dictionary")
        }
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard rootDomain != IO_OBJECT_NULL else {
            throw AwakeError("find IOPMrootDomain")
        }
        defer { IOObjectRelease(rootDomain) }

        return try Snapshot(
            onAC: CFEqual(source, kIOPSACPowerValue as CFString),
            sleepDisabled: boolProperty("SleepDisabled", on: rootDomain),
            lidClosed: boolProperty("AppleClamshellState", on: rootDomain),
            lidCausesSleep: boolProperty("AppleClamshellCausesSleep", on: rootDomain),
            batteryPercent: batteryPercent(from: info)
        )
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

    private static func boolProperty(_ key: String, on service: io_service_t) throws -> Bool? {
        guard let value = IORegistryEntryCreateCFProperty(
            service, key as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() else { return nil }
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
            let code = String(format: "0x%08x", UInt32(bitPattern: result))
            throw AwakeError("\(operation) \(type.rawValue) assertion: IOKit error \(code)")
        }
    }
}
