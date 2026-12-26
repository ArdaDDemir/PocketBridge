import CryptoKit
import Darwin
import Foundation

// Encrypted channels over the local Wi-Fi network. Files are handled here; screen mirroring
// (ScreenMirrorReceiver.swift) uses the cipher and socket helpers at the end of this file.
//
// This file must not use anything else from the app: the tests compile it without the rest and run it
// against the phone's WifiTransfer.java.

/// Sends and receives single files over Wi-Fi.
///
/// The Mac opens a server for exactly one client per file and returns an `Offer` with its address and
/// a new key. The offer reaches the phone through the encrypted Bluetooth channel, so nobody else on
/// the network can read the file or slip in another one. But the first device that connects is taken for
/// the phone. If it is another one, the phone gets nothing, although the Mac has sent the file.
///
/// The stream is a series of chunks, each a 4-byte big-endian length followed by the ciphertext and its
/// 16-byte tag. A length of 0 ends the file. The callbacks run on a background queue.
enum WifiFileTransferServer {
    private static let chunkSize = 65_536
    private static let noncePrefix: [UInt8] = [0x57, 0x46, 0x54, 0x00] // "WFT\0"

    /// Everything the phone needs to connect.
    struct Offer {
        let transferId: String
        let host: String
        let port: Int
        let keyBase64: String
    }

    // MARK: Mac → phone

    /// Offers a file to the phone and streams it once the phone connects.
    /// - Returns: nil when the Mac has no address on a local network.
    static func startSendServer(
        fileURL: URL,
        transferId: String,
        onProgress: @escaping (Int) -> Void,
        onComplete: @escaping (Result<Int, Error>) -> Void
    ) -> Offer? {
        serveOneClient(
            transferId: transferId,
            timeoutSeconds: 20,
            timeoutError: WifiTransferError(text: "Phone Wi-Fi connection timed out"),
            onComplete: onComplete
        ) { client, cipher in
            try sendFile(at: fileURL, to: client, cipher: cipher, onProgress: onProgress)
        }
    }

    private static func sendFile(at url: URL, to client: Int32, cipher: WifiChannelCipher,
                                 onProgress: (Int) -> Void) throws -> Int {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var chunkNumber: UInt64 = 0
        var sentBytes = 0
        while let chunk = try file.read(upToCount: chunkSize), !chunk.isEmpty {
            chunkNumber += 1
            let sealed = try cipher.seal(chunk, number: chunkNumber)
            try LANSocket.writeUInt32(UInt32(sealed.count), to: client)
            try LANSocket.write(sealed, to: client)
            sentBytes += chunk.count
            onProgress(sentBytes)
        }
        try LANSocket.writeUInt32(0, to: client) // end of file
        return sentBytes
    }

    // MARK: Phone → Mac

    /// Offers the phone a place to upload a file to, and writes what arrives straight to disk.
    /// - Returns: nil when the Mac has no address on a local network.
    static func startReceiveServer(
        destinationURL: URL,
        transferId: String,
        onProgress: @escaping (Int) -> Void,
        onComplete: @escaping (Result<(bytes: Int, sha256: String), Error>) -> Void
    ) -> Offer? {
        serveOneClient(
            transferId: transferId,
            timeoutSeconds: 25,
            timeoutError: WifiTransferError(text: "Phone Wi-Fi upload timed out"),
            onComplete: onComplete
        ) { client, cipher in
            try receiveFile(to: destinationURL, from: client, cipher: cipher, onProgress: onProgress)
        }
    }

    private static func receiveFile(to url: URL, from client: Int32, cipher: WifiChannelCipher,
                                    onProgress: (Int) -> Void) throws -> (bytes: Int, sha256: String) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        var hasher = SHA256()
        var chunkNumber: UInt64 = 0
        var receivedBytes = 0
        while true {
            let length = Int(try LANSocket.readUInt32(from: client))
            if length == 0 { break }
            guard length >= WifiChannelCipher.tagSize && length <= chunkSize + 64 else {
                throw WifiTransferError(text: "Invalid encrypted frame size: \(length)")
            }
            let sealed = try LANSocket.read(length, from: client)
            chunkNumber += 1
            let chunk = try cipher.open(sealed, number: chunkNumber)
            try file.write(contentsOf: chunk)
            hasher.update(data: chunk)
            receivedBytes += chunk.count
            onProgress(receivedBytes)
        }
        let sha256 = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (receivedBytes, sha256)
    }

    // MARK: Server

    /// What sending and receiving have in common: open the server, wait for the phone in the
    /// background, run the transfer and report its result exactly once.
    private static func serveOneClient<Output>(
        transferId: String,
        timeoutSeconds: Int,
        timeoutError: Error,
        onComplete: @escaping (Result<Output, Error>) -> Void,
        transfer: @escaping (_ client: Int32, _ cipher: WifiChannelCipher) throws -> Output
    ) -> Offer? {
        guard let host = LANSocket.ownAddress() else { return nil }
        let cipher = WifiChannelCipher(noncePrefix: noncePrefix)
        guard let (listener, port) = LANSocket.listen(on: host) else { return nil }

        DispatchQueue.global(qos: .userInitiated).async {
            defer { close(listener) }
            guard LANSocket.waitForClient(on: listener, timeoutSeconds: timeoutSeconds),
                  let client = LANSocket.accept(on: listener) else {
                onComplete(.failure(timeoutError))
                return
            }
            defer { close(client) }
            LANSocket.setTimeout(seconds: 60, for: client)
            onComplete(Result { try transfer(client, cipher) })
        }
        return Offer(transferId: transferId, host: host, port: port, keyBase64: cipher.keyBase64)
    }
}

/// The phone could not be reached over Wi-Fi, or the connection broke. The text is for the event log.
struct WifiTransferError: LocalizedError {
    let text: String

    var errorDescription: String? { text }
}

/// Encrypts one Wi-Fi channel with AES-256-GCM and a random key of its own.
///
/// GCM is only safe when a nonce is never used twice under one key. The nonce consists of a prefix, which
/// differs between the kinds of channels, and the number of the chunk; the caller has to count up.
struct WifiChannelCipher {
    static let tagSize = 16

    let noncePrefix: [UInt8]
    private let key = SymmetricKey(size: .bits256)

    /// The key as it is sent to the phone.
    var keyBase64: String {
        key.withUnsafeBytes { Data($0).base64EncodedString() }
    }

    /// Returns the ciphertext followed by the tag.
    func seal(_ plain: Data, number: UInt64) throws -> Data {
        let box = try AES.GCM.seal(plain, using: key, nonce: nonce(for: number))
        return box.ciphertext + box.tag
    }

    /// Throws when the chunk was tampered with or `number` is not the one it was sealed with.
    func open(_ sealed: Data, number: UInt64) throws -> Data {
        let box = try AES.GCM.SealedBox(
            nonce: nonce(for: number),
            ciphertext: sealed.dropLast(Self.tagSize),
            tag: sealed.suffix(Self.tagSize)
        )
        return try AES.GCM.open(box, using: key)
    }

    private func nonce(for number: UInt64) throws -> AES.GCM.Nonce {
        var bytes = Data(noncePrefix)
        withUnsafeBytes(of: number.bigEndian) { bytes.append(contentsOf: $0) }
        return try AES.GCM.Nonce(data: bytes)
    }
}

/// Blocking TCP calls, just enough for one phone on the local network. Sockets are plain file
/// descriptors; whoever gets one closes it.
enum LANSocket {

    /// The address on which the Mac opens its servers; nil = it is not on a local network. Only the tests
    /// replace this function: with 127.0.0.1 they need no network, and no other computer can reach them.
    static var ownAddress: () -> String? = findOwnAddress

    /// The Mac's IPv4 address on the local network. The built-in interfaces en0 and en1 win over
    /// others such as VPNs. Self-assigned addresses (169.254.…) do not count: no phone can reach them.
    private static func findOwnAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        var fallback: String?
        for interface in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = interface.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  let ip = numericAddress(address), !ip.hasPrefix("169.254.") else { continue }
            let name = String(cString: interface.pointee.ifa_name)
            if name == "en0" || name == "en1" { return ip }
            if fallback == nil { fallback = ip }
        }
        return fallback
    }

    private static func numericAddress(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                                 nil, 0, NI_NUMERICHOST)
        return result == 0 ? String(cString: host) : nil
    }

    /// Opens a server on a free port. It listens only on the address the phone will connect to, so it
    /// cannot be reached through a VPN or a second network.
    static func listen(on host: String) -> (listener: Int32, port: Int)? {
        let listener = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        var addressSize = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(addressSize)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0 // the system picks a free port
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else {
            close(listener)
            return nil
        }
        let isListening = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, addressSize) == 0
                    && Darwin.listen(listener, 1) == 0
                    && getsockname(listener, $0, &addressSize) == 0
            }
        }
        guard isListening else {
            close(listener)
            return nil
        }
        return (listener, Int(UInt16(bigEndian: address.sin_port)))
    }

    /// Waits until a client connects (true) or the time is up (false).
    static func waitForClient(on listener: Int32, timeoutSeconds: Int) -> Bool {
        var request = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        return poll(&request, 1, Int32(timeoutSeconds * 1000)) > 0
    }

    static func accept(on listener: Int32) -> Int32? {
        let client = Darwin.accept(listener, nil, nil)
        guard client >= 0 else { return nil }
        // Without this, writing to a connection that the phone has closed ends the whole app (SIGPIPE).
        var yes: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        return client
    }

    /// Makes reading and writing fail when the other side is silent for this long, for example because it
    /// has left the network. Without it, both would wait forever; 0 takes the limit away again.
    static func setTimeout(seconds: Int, for socket: Int32) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, size)
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &timeout, size)
    }

    /// Makes reading fail about 11 seconds after the other side has vanished, for example because its Wi-Fi was
    /// turned off. Silence alone does no harm, unlike with `setTimeout`: as long as the other side is there,
    /// its system answers these questions.
    static func enableKeepAlive(for socket: Int32) {
        let options: [(level: Int32, name: Int32, value: Int32)] = [
            (SOL_SOCKET, SO_KEEPALIVE, 1),
            (IPPROTO_TCP, TCP_KEEPALIVE, 5), // ask after 5 seconds of silence
            (IPPROTO_TCP, TCP_KEEPINTVL, 2), // and then every 2 seconds
            (IPPROTO_TCP, TCP_KEEPCNT, 3) // give up after 3 questions without an answer
        ]
        for option in options {
            var value = option.value
            setsockopt(socket, option.level, option.name, &value, socklen_t(MemoryLayout<Int32>.size))
        }
    }

    static func write(_ data: Data, to socket: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < data.count {
                let sent = Darwin.send(socket, base.advanced(by: offset), data.count - offset, 0)
                if sent <= 0 { throw WifiTransferError(text: "TCP write error") }
                offset += sent
            }
        }
    }

    static func writeUInt32(_ value: UInt32, to socket: Int32) throws {
        try write(withUnsafeBytes(of: value.bigEndian) { Data($0) }, to: socket)
    }

    /// Reads exactly `count` bytes; throws when the other side closes the connection before that.
    static func read(_ count: Int, from socket: Int32) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < count {
                let received = Darwin.recv(socket, base.advanced(by: offset), count - offset, 0)
                if received <= 0 { throw WifiTransferError(text: "TCP stream closed unexpectedly") }
                offset += received
            }
        }
        return data
    }

    static func readUInt32(from socket: Int32) throws -> UInt32 {
        try read(4, from: socket).reduce(0) { $0 << 8 | UInt32($1) }
    }
}
