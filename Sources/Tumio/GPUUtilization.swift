import Foundation
import IOKit

enum GPUUtilizationReader {
    /// System-wide GPU utilization reported by the IOAccelerator performance
    /// statistics (the same percent shown by Apple Silicon GPU monitors).
    static func sample() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            guard let property = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any],
                  let value = property["Device Utilization %"] as? NSNumber else {
                continue
            }
            return value.doubleValue
        }
        return nil
    }
}
