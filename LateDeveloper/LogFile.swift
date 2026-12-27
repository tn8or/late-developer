import CoreTransferable
import Foundation

/// Which phone or Mac a log comes from. The model is Apple's own code, such as "iPhone13,2" for iPhone 12.
struct Phone {
    var model: String

    static var current: Phone {
        #if os(macOS)
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var name = [UInt8](repeating: 0, count: size)
        sysctlbyname("hw.model", &name, &size, nil, 0)
        return Phone(model: String(decoding: name.prefix { $0 != 0 }, as: UTF8.self))
        #else
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        // The simulator reports the Mac's processor instead.
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
        return Phone(model: model)
        #endif
    }
}

/// The log as a CSV file, named after the phone so that logs from two different models can be told apart.
struct LogFile: Transferable {
    var phone: Phone
    var csv: String

    var name: String { "late-developer-\(phone.model.replacingOccurrences(of: ",", with: "-")).csv" }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.csv.utf8) }
            .suggestedFileName { $0.name }
    }
}
