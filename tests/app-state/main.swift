import Foundation

// What the Mac app does with a phone: the whole app without its windows, and a phone inside the same program.
//
// Every test is a sentence about what the app promises, and stands in the file of its topic. To add one, write it
// there; to add a topic, call its function below. TestSupport.swift has the parts that tests are made of, and
// FakePhone.swift the phone.

// Line by line, so that nothing is lost if the program crashes.
setvbuf(stdout, nil, _IOLBF, 0)
// If the app closes a Wi-Fi connection, the phone's end has to get an error and not kill this program.
signal(SIGPIPE, SIG_IGN)

refuseToRunUnprotected()
try bundlePhoneApp()
FakeNotificationCenter.install()
// Wi-Fi connections stay inside this computer: the tests need no network, and the firewall has nothing to ask.
LANSocket.ownAddress = { "127.0.0.1" }

testConnecting()
testLostPhone()
testPhoneStatus()
testPhoneUpdate()
testNotConnected()
testFilesToPhone()
testFilesFromPhone()
testFilesOverWifi()
testMessages()
testCalls()
testContacts()
testNotifications()
testPhotos()
testTestCenter()
testMirroring()

forgetSettings()
print(failedTests == 0 ? "all \(finishedTests) tests passed" : "\(failedTests) of \(finishedTests) tests failed")
exit(failedTests == 0 ? 0 : 1)
