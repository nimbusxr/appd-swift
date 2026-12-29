import Foundation

/// What was said of something, as dictionaries, arrays, numbers and texts, whoever read it. What is not there is null, empty or nothing, and never an error.
struct Said {
    let it: Any?
    init(_ it: Any?) { self.it = it is NSNull ? nil : it }

    subscript(name: String) -> Said { Said((it as? NSDictionary)?[name]) }
    func has(_ name: String) -> Bool { (it as? NSDictionary)?[name] != nil }
    var isNull: Bool { it == nil }
    var list: [Said] { (it as? NSArray)?.map { Said($0) } ?? [] }
    var number: Double? { (it as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue } }
    var text: String { it as? String ?? "" }
}
