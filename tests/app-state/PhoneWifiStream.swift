import CryptoKit
import Foundation

/// The phone's end of an encrypted Wi-Fi connection to the Mac, for one file or for the picture of the phone's screen.
/// See "Wi-Fi streams" and "Screen mirroring stream" in docs/PROTOCOL.md.
///
/// All calls block until they are done. The Mac's end works on a thread of its own, so it can go on meanwhile. The
/// connection stays open until `hangUp` or the end of the program.
final class PhoneWifiStream {
    private static let chunkSize = 65_536

    private let socket: Int32
    private let cipher: PhoneCipher
    /// Number of the next packet, from which its nonce is made.
    private var number: UInt64

    /// Connects to the server that the Mac has opened for a file. `offer` has its address and the key.
    convenience init(forFile offer: WireMessage) throws {
        try self.init(offer, noncePrefix: "WFT\0", firstNumber: 1)
    }

    /// Connects to the Mac's server for the screen, and says with which frame the picture begins.
    convenience init(forScreen request: WireMessage, firstFrame: UInt64) throws {
        try self.init(request, noncePrefix: "MIR\0", firstNumber: firstFrame)
        let firstNumber = withUnsafeBytes(of: firstFrame.bigEndian) { Data($0) }
        try LANSocket.write(Data("MIR2".utf8) + firstNumber, to: socket)
    }

    private init(_ offer: WireMessage, noncePrefix: String, firstNumber: UInt64) throws {
        let key = SymmetricKey(data: Data(base64Encoded: offer.keyBase64 ?? "") ?? Data())
        cipher = PhoneCipher(key: key, noncePrefix: noncePrefix)
        number = firstNumber
        socket = try Self.connect(to: offer.host ?? "", port: offer.port ?? 0)
    }

    private static func connect(to host: String, port: Int) throws -> Int32 {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        inet_pton(AF_INET, host, &address.sin_addr)
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            close(socket)
            throw TestError(description: "the phone cannot connect to \(host):\(port)")
        }
        return socket
    }

    // MARK: Sending and receiving

    func send(_ content: Data) throws {
        let sealed = try cipher.seal(content, number: number)
        number += 1
        try LANSocket.writeUInt32(UInt32(sealed.count), to: socket)
        try LANSocket.write(sealed, to: socket)
    }

    /// Tells the Mac that the file is complete, or that mirroring was ended on the phone.
    func sendEnd() throws {
        try LANSocket.writeUInt32(0, to: socket)
    }

    func sendFile(_ content: Data) throws {
        for start in stride(from: 0, to: content.count, by: Self.chunkSize) {
            try send(content.dropFirst(start).prefix(Self.chunkSize))
        }
        try sendEnd()
    }

    func receiveFile() throws -> Data {
        var content = Data()
        while true {
            let length = try LANSocket.readUInt32(from: socket)
            if length == 0 { return content }
            content += try cipher.open(LANSocket.read(Int(length), from: socket), number: number)
            number += 1
        }
    }

    /// Closes the connection. Without `sendEnd`, it looks to the Mac as if the connection were lost.
    func hangUp() {
        close(socket)
    }
}
