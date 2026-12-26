import Foundation

// The photos on the phone (AppState+Photos.swift): the list, which comes in pages, and single photos.

func testPhotos() {
    /// A photo as the phone describes it. The larger the number, the older the photo.
    func photo(_ number: Int) -> [String: Any] {
        ["id": "\(number)", "name": "photo-\(number).jpg", "ts": 1_766_000_000_000 - number * 60_000, "size": 50_000,
         "w": 4000, "h": 3000, "mime": "image/jpeg"]
    }

    /// One answer of the phone. The first page has the newest photos; for every other page, the Mac asks with a time
    /// (`ts`), and gets photos that are older.
    func page(_ photos: ClosedRange<Int>, isFirst: Bool = false) -> [String: Any?] {
        ["type": "photos_list_response", "photos": photos.map(photo), "ts": isFirst ? 0 : 1_766_000_000_000]
    }

    test("the pages of the photo list are put together without duplicates") { state in
        let phone = try connectPhone(to: state)
        phone.send(page(1...3, isFirst: true))
        phone.send(page(3...5))
        check("the photos", state.phonePhotos.map(\.id), expected: ["1", "2", "3", "4", "5"])
        check("the app expects more", state.photosHasMore, expected: true)
    }

    test("without the permissions for photos and the call log, the Mac says so") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "photos_list_response", "error": "permission"])
        check("the one for photos is shown as missing", state.photosPermissionMissing, expected: true)
        phone.send(["type": "call_log_response", "error": "permission"])
        check("the one for the call log is shown as missing", state.callLogPermissionMissing, expected: true)
    }

    test("the photo list ends when a page brings nothing new") { state in
        let phone = try connectPhone(to: state)
        phone.send(page(1...3, isFirst: true))
        phone.send(page(3...3))
        check("the photos", state.phonePhotos.map(\.id), expected: ["1", "2", "3"])
        check("the app expects more", state.photosHasMore, expected: false)
    }

    test("a photo is fetched once, however many parts of the app ask for it") { state in
        let phone = try connectPhone(to: state)
        phone.send(page(7...7, isFirst: true))
        var answers: [URL?] = []
        state.withPhotoFile("7") { answers.append($0) }
        state.withPhotoFile("7") { answers.append($0) }

        let request = try phone.receive("photo_fetch_request")
        check("the wanted photo", request.requestId, expected: "7")
        phone.sendFile("photo-7.jpg", sampleBytes(50_000), moreFields: ["purpose": "photo", "requestId": "7"])
        check("the answers", answers.map { $0?.lastPathComponent }, expected: ["photo-7.jpg", "photo-7.jpg"])
        check("the saved file has the same bytes", savedFile("photo-7.jpg", in: state) == sampleBytes(50_000),
              expected: true)
        check("questions to the phone", phone.messages("photo_fetch_request").count, expected: 1)
    }

    test("whoever waits for a photo is told when the phone cannot send it") { state in
        let phone = try connectPhone(to: state)
        var answers: [URL?] = []
        state.withPhotoFile("8") { answers.append($0) }
        _ = try phone.receive("photo_fetch_request")
        phone.sendFile("photo-8.jpg", Data(), ok: false, moreFields: ["purpose": "photo", "requestId": "8"])
        check("the answer", answers, expected: [nil])
        check("photos that are shown as loading", state.photoFetching, expected: [])
    }
}
