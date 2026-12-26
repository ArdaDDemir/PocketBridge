import Foundation

// The tests of the Test Center. `SelfTestRunner.swift` runs them one after the other.

extension SelfTestRunner {

    /// One line of the Test Center and the method behind it.
    struct Test {
        let id: String
        let title: String
        let subtitle: String
        let run: (SelfTestRunner) -> (RunningTest) -> Void
    }

    /// All tests, in the order in which they run. To add one, write its method below and add a line here.
    static var allTests: [Test] {
        [
            Test(id: "bt", title: L("1. Bluetooth RFCOMM Connection"),
                 subtitle: L("Channel opening and device identity"),
                 run: SelfTestRunner.testConnection),
            Test(id: "tofu", title: L("2. Persistent Device Identity (TOFU P-256 ECDSA)"),
                 subtitle: L("Signed handshake and pinned device fingerprint"),
                 run: SelfTestRunner.testPinnedIdentity),
            Test(id: "e2ee", title: L("3. End-to-End Encryption (AES-256-GCM)"),
                 subtitle: L("P-256 ECDH session and 6-digit fingerprint match"),
                 run: SelfTestRunner.testEncryption),
            Test(id: "echo", title: L("4. Two-Way UTF-8 Echo & Latency"),
                 subtitle: L("Turkish character integrity and round-trip speed (ms)"),
                 run: SelfTestRunner.testEcho),
            Test(id: "perms", title: L("5. Phone Permission Check"),
                 subtitle: L("Bluetooth, notification access, SMS, contacts, call permissions"),
                 run: SelfTestRunner.testPhonePermissions),
            Test(id: "notif", title: L("6. Notification Center Bridge"),
                 subtitle: L("Live test notification from the phone to Notification Center"),
                 run: SelfTestRunner.testNotification),
            Test(id: "sms", title: L("7. SMS & MMS Read / Send Readiness"),
                 subtitle: L("Phone SMS database access and the SEND_SMS permission (sends no SMS)"),
                 run: SelfTestRunner.testSms),
            Test(id: "contacts", title: L("8. Contact Sync"),
                 subtitle: L("Reading the contact list from the phone and search-by-name readiness"),
                 run: SelfTestRunner.testContacts),
            Test(id: "clip", title: L("9. Universal Clipboard Test"),
                 subtitle: L("Clipboard write/verify over the encrypted channel"),
                 run: SelfTestRunner.testClipboard),
            Test(id: "file_bt", title: L("10. Bluetooth File Integrity (64 KB SHA-256)"),
                 subtitle: L("Byte-for-byte check of 64 KB of random data and the Bluetooth speed"),
                 run: SelfTestRunner.testBluetoothFile),
            Test(id: "file_wifi", title: L("11. Wi-Fi Accelerated Transfer (512 KB AES-GCM)"),
                 subtitle: L("Encrypted transfer speed and SHA-256 test over local LAN TCP"),
                 run: SelfTestRunner.testWifiFile),
            Test(id: "caps", title: L("12. Link Opening, Media, Camera & Battery Readiness"),
                 subtitle: L("Browser, MediaSession, camera, AudioManager, TelecomManager"),
                 run: SelfTestRunner.testCapabilities),
            Test(id: "mirror", title: L("13. Screen Mirroring & Accessibility Readiness"),
                 subtitle: L("Local Wi-Fi IP, H.264 receiver and remote input service"),
                 run: SelfTestRunner.testMirroring),
            Test(id: "hfp", title: L("14. Bluetooth HFP (Voice Call) Profile"),
                 subtitle: L("Phone HFP Audio Gateway (0x111F) SDP record check"),
                 run: SelfTestRunner.testHandsFree)
        ]
    }

    // MARK: Connection and encryption

    private func testConnection(_ test: RunningTest) {
        let state = test.state
        guard state.connectionState.isConnected else {
            test.finish(.failed(L("Not connected — connect to your phone first.")))
            skipTests(after: test, reason: L("Skipped (no Bluetooth connection)"))
            return
        }
        let phone = state.remoteDeviceName.isEmpty ? state.selectedAddress : state.remoteDeviceName
        test.finish(.passed(L("Connected: %@", phone)))
    }

    private func testPinnedIdentity(_ test: RunningTest) {
        let fingerprint = test.state.peerIdentityFingerprint
        if !fingerprint.isEmpty {
            test.finish(.passed(L("P-256 ECDSA identity pinned: %@…", String(fingerprint.prefix(16)))))
        } else {
            test.finish(.failed(L("Persistent device identity not verified")))
        }
    }

    private func testEncryption(_ test: RunningTest) {
        let state = test.state
        guard state.e2eeEstablished else {
            test.finish(.failed(L("E2EE not established!")))
            return
        }
        sendAndWait(testName: "e2ee_verify", timeout: 8.0) { reply in
            guard let reply = reply else {
                test.finish(.failed(L("No E2EE verification reply from the phone")))
                return
            }
            let phoneCode = reply.safetyCode ?? ""
            if reply.ok == true && phoneCode == state.e2eeSafetyCode && !phoneCode.isEmpty {
                test.finish(.passed(L("AES-256-GCM active — fingerprint match: %@", phoneCode)))
            } else {
                test.finish(.failed(L("Fingerprint mismatch! Mac=%@ Phone=%@", state.e2eeSafetyCode, phoneCode)))
            }
        }
    }

    private func testEcho(_ test: RunningTest) {
        // Non-ASCII letters on purpose: they break first when a side mixes up text encodings.
        let probe = "PocketBridge-Türkçe-Test-ğüşiöçĞÜŞİÖÇ-v4"
        sendAndWait(testName: "echo", text: probe, timeout: 8.0) { reply in
            guard let reply = reply else {
                test.finish(.failed(L("No echo reply")))
                return
            }
            let elapsedMs = max(1, Int(test.elapsed * 1000))
            if reply.ok == true && reply.text == probe {
                test.finish(.passed(L("UTF-8 integrity OK (%ld ms)", elapsedMs)))
            } else {
                test.finish(.failed(L("Text corrupted")))
            }
        }
    }

    // MARK: Phone permissions and data

    private func testPhonePermissions(_ test: RunningTest) {
        sendAndWait(testName: "permissions", timeout: 8.0) { reply in
            guard let permissions = reply?.permissions else {
                test.finish(.failed(L("Could not get the permission report")))
                return
            }
            let missing = permissions.filter { !$0.value }.map { $0.key }.sorted()
            if missing.isEmpty {
                test.finish(.passed(L("All %ld Android permissions granted", permissions.count)))
            } else {
                test.finish(.warning(L("Missing permissions: %@", missing.joined(separator: ", "))))
            }
        }
    }

    private func testNotification(_ test: RunningTest) {
        let state = test.state
        sendAndWait(testName: "notification_probe", timeout: 8.0) { reply in
            guard let reply = reply, reply.ok == true else {
                test.finish(.failed(reply?.error ?? L("Notification test did not answer")))
                return
            }
            state.notificationBridge.post(NotificationItem(
                key: "selftest-\(UUID().uuidString)",
                packageName: "com.ardademir.pocketbridge.selftest",
                appName: "PocketBridge Test",
                title: L("Notification bridge working"),
                text: reply.detail ?? L("Encrypted notification path phone → Mac verified."),
                subText: L("E2EE: %@", state.e2eeSafetyCode),
                timestamp: Date().millisecondsSince1970,
                canReply: false,
                iconData: nil
            ))
            if state.notificationsAllowed {
                test.finish(.passed(L("Test notification posted to Notification Center")))
            } else {
                test.finish(.warning(L("Data arrived but the macOS notification permission is off")))
            }
        }
    }

    private func testSms(_ test: RunningTest) {
        sendAndWait(testName: "sms_probe", timeout: 10.0) { reply in
            Self.report(reply, of: test,
                        passed: L("SMS read/send ready"),
                        refused: L("SMS permissions missing"),
                        noReply: L("SMS test timed out"))
        }
    }

    private func testContacts(_ test: RunningTest) {
        sendAndWait(testName: "contacts_probe", timeout: 10.0) { reply in
            Self.report(reply, of: test,
                        passed: L("Contacts read"),
                        refused: L("Contacts permission off"),
                        noReply: L("Contacts test did not answer"))
        }
    }

    private func testClipboard(_ test: RunningTest) {
        let probe = "PocketBridge test \(Int.random(in: 1000...9999))"
        sendAndWait(testName: "clipboard_probe", text: probe, timeout: 8.0) { reply in
            Self.report(reply, of: test,
                        passed: L("Clipboard write to the phone verified"),
                        refused: L("Could not write the clipboard"),
                        noReply: L("Clipboard test did not answer"))
        }
    }

    // MARK: File transfer

    private func testBluetoothFile(_ test: RunningTest) {
        let data = Self.randomData(count: 65_536)
        let expectedHash = E2EESession.sha256Hex(data)
        sendAndWait(testName: "file_hash", dataBase64: data.base64EncodedString(), timeout: 20.0) { reply in
            guard let reply = reply else {
                test.finish(.failed(L("64 KB Bluetooth file test timed out")))
                return
            }
            let kilobytesPerSecond = Int(64.0 / max(0.01, test.elapsed))
            if reply.ok == true && reply.sha256 == expectedHash {
                test.finish(.passed(L("64 KB SHA-256 matched exactly (~%ld KB/s)", kilobytesPerSecond)))
            } else {
                test.finish(.failed(L("SHA-256 mismatch!")))
            }
        }
    }

    /// Wi-Fi problems are only warnings, because every transfer can fall back to Bluetooth.
    private func testWifiFile(_ test: RunningTest) {
        let data = Self.randomData(count: 524_288)
        let expectedHash = E2EESession.sha256Hex(data)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketbridge-probe-\(UUID().uuidString).bin")
        try? data.write(to: file)

        guard let offer = WifiFileTransferServer.startSendServer(
            fileURL: file,
            transferId: "probe-\(UUID().uuidString)",
            onProgress: { _ in },
            onComplete: { _ in try? FileManager.default.removeItem(at: file) }
        ) else {
            try? FileManager.default.removeItem(at: file)
            test.finish(.warning(L("No local Wi-Fi IP found on the Mac — using the Bluetooth fallback")))
            return
        }

        sendAndWait(testName: "wifi_probe", offer: offer, timeout: 12.0) { reply in
            guard let reply = reply else {
                let hint = L("Wi-Fi unreachable (different network or firewall) — Bluetooth fallback active")
                test.finish(.warning(hint))
                return
            }
            let megabytesPerSecond = String(format: "%.1f", 0.5 / max(0.01, test.elapsed))
            if reply.ok == true && reply.sha256 == expectedHash {
                test.finish(.passed(L("512 KB AES-256-GCM verified over Wi-Fi (~%@ MB/s, %@)",
                                      megabytesPerSecond, offer.host)))
            } else {
                test.finish(.warning(reply.error ?? L("Wi-Fi test failed — Bluetooth fallback active")))
            }
        }
    }

    // MARK: Phone features

    private func testCapabilities(_ test: RunningTest) {
        sendAndWait(testName: "capabilities", timeout: 8.0) { reply in
            Self.report(reply, of: test,
                        passed: L("Link opening, media, camera and call services ready"),
                        refused: L("Partial support"),
                        noReply: L("Capability query did not answer"))
        }
    }

    private func testMirroring(_ test: RunningTest) {
        let macAddress = LANSocket.ownAddress()
        sendAndWait(testName: "mirror_probe", timeout: 8.0) { reply in
            guard let reply = reply else {
                test.finish(.warning(L("No screen mirroring readiness reply")))
                return
            }
            let macNote = macAddress.map { L("Mac IP: %@", $0) } ?? L("No Mac Wi-Fi IP")
            let summary = [macNote, reply.detail].compactMap { $0 }.joined(separator: " | ")
            test.finish(reply.ok == true ? .passed(summary) : .warning(summary))
        }
    }

    private func testHandsFree(_ test: RunningTest) {
        let state = test.state
        let hasAudioGateway = state.bluetooth.supportsHandsFreeAudioGateway(address: state.selectedAddress)
        if state.hfpSCOOpen {
            test.finish(.passed(L("HFP + SCO audio channel is currently OPEN")))
        } else if state.hfpConnected {
            test.finish(.passed(L("HFP connected — try SCO audio from the Calls tab")))
        } else if hasAudioGateway {
            let hint = L("Phone HFP Audio Gateway (0x111F) found — switch to the Calls tab for a live test")
            test.finish(.passed(hint))
        } else {
            test.finish(.warning(L("No HFP record cached yet — try it live with Connect HFP in the Calls tab")))
        }
    }

    // MARK: Helpers

    /// For tests that end with a plain "ok" or a reason from the phone. A refusal is only a warning,
    /// because it usually means that the user has not granted a permission.
    private static func report(_ reply: WireMessage?, of test: RunningTest,
                               passed: String, refused: String, noReply: String) {
        guard let reply = reply else {
            test.finish(.failed(noReply))
            return
        }
        if reply.ok == true {
            test.finish(.passed(reply.detail ?? passed))
        } else {
            test.finish(.warning(reply.error ?? refused))
        }
    }

    private static func randomData(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }
}
