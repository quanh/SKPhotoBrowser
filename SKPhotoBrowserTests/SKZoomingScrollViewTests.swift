import XCTest
@testable import SKPhotoBrowser

@MainActor
final class SKZoomingScrollViewTests: XCTestCase {
    private let viewport = CGRect(x: 0, y: 0, width: 320, height: 480)

    private func image(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { _ in }
    }

    func testProgressReplacesZoomedPreviewInImageCoordinates() {
        let page = SKZoomingScrollView(frame: viewport)
        let photo = SKPhoto.photoWithImage(image(160, 80))
        page.photo = photo
        page.zoomScale = 3
        photo.underlyingImage = image(640, 480)
        photo.progressChanged?(photo)

        let displayed = expectation(description: "progress callback applied")
        DispatchQueue.main.async {
            page.layoutIfNeeded()
            XCTAssertEqual(page.imageView.bounds.size, CGSize(width: 640, height: 480))
            XCTAssertEqual(page.zoomScale, 0.5, accuracy: 0.001)
            XCTAssertEqual(page.imageView.frame, CGRect(x: 0, y: 120, width: 320, height: 240))
            displayed.fulfill()
        }
        wait(for: [displayed], timeout: 2)
    }

    func testZoomCentersOnlySmallerAxesAndKeepsToolbarOffset() {
        let browser = SKPhotoBrowser(photos: [SKPhoto.photoWithImage(image(160, 80))])
        let page = SKZoomingScrollView(frame: viewport, browser: browser)
        page.displayImage(image(160, 80))
        XCTAssertEqual(page.minimumZoomScale, 2)
        page.zoomScale = 3
        page.layoutIfNeeded()
        XCTAssertEqual(page.imageView.frame, CGRect(x: 0, y: 132, width: 480, height: 240))
        XCTAssertEqual(page.imageView.bounds.size, CGSize(width: 160, height: 80))
        withExtendedLifetime(browser) {}
    }

    func testEmptyImageCannotInvalidateLongPhotoOrPreventReuse() {
        let original = SKPhotoBrowserOptions.longPhotoWidthMatchScreen
        SKPhotoBrowserOptions.longPhotoWidthMatchScreen = true
        defer { SKPhotoBrowserOptions.longPhotoWidthMatchScreen = original }
        let page = SKZoomingScrollView(frame: viewport)
        let valid = image(100, 400)
        page.displayImage(valid)
        page.displayImage(UIImage())
        page.layoutIfNeeded()
        XCTAssertTrue(page.imageView.image === valid)
        XCTAssertEqual(page.imageView.bounds.width, SKMesurement.screenWidth)
        XCTAssertEqual(page.imageView.bounds.height, SKMesurement.screenWidth * 4, accuracy: 0.001)
        XCTAssertEqual(page.minimumZoomScale, 1)
        XCTAssertEqual(page.maximumZoomScale, 2.5)
        page.prepareForReuse()
        page.displayImage(image(640, 320))
        XCTAssertEqual(page.minimumZoomScale, 0.5)
    }

    func testRepeatedZoomAndReplacementKeepsFiniteGeometry() {
        let page = SKZoomingScrollView(frame: viewport)
        let images = [image(160, 80), image(641, 321), image(1700, 76)]
        for index in 0..<60 {
            let next = images[index % images.count]
            page.displayImage(next)
            page.zoomScale = page.maximumZoomScale
            page.displayImage(UIImage())
            page.layoutIfNeeded()
            XCTAssertEqual(page.imageView.bounds.size, next.size)
            XCTAssertTrue(page.imageView.center.x.isFinite && page.imageView.center.y.isFinite)
            XCTAssertTrue(page.zoomScale.isFinite && page.zoomScale >= page.minimumZoomScale)
        }
    }

    func testVideoWithoutCoverUsesViewportAndCanBeReusedForPhotos() {
        let page = SKZoomingScrollView(frame: viewport)
        page.displayImage(image(160, 80))
        page.zoomScale = 3
        page.photo = SKPhoto(videoURL: URL(fileURLWithPath: "/tmp/fixture.mov"), holder: nil)
        page.layoutIfNeeded()
        XCTAssertTrue(page.shouldShowVideoControls)
        XCTAssertEqual(page.imageView.bounds.size, viewport.size)
        XCTAssertEqual(page.zoomScale, 1)
        page.prepareForReuse()
        page.photo = SKPhoto.photoWithImage(image(320, 160))
        XCTAssertFalse(page.shouldShowVideoControls)
        XCTAssertEqual(page.imageView.bounds.size, CGSize(width: 320, height: 160))
    }

    func testRotationRefitsZoomedImageAndAllowsPanning() {
        let page = SKZoomingScrollView(frame: viewport)
        page.displayImage(image(640, 320))
        page.zoomScale = 2
        page.contentOffset = CGPoint(x: 200, y: 40)
        page.layoutIfNeeded()
        XCTAssertEqual(page.contentOffset, CGPoint(x: 200, y: 40))
        XCTAssertEqual(page.imageView.frame.origin, .zero)

        page.frame = CGRect(x: 0, y: 0, width: 480, height: 320)
        page.setMaxMinZoomScalesForCurrentBounds()
        page.layoutIfNeeded()
        XCTAssertEqual(page.imageView.bounds.size, CGSize(width: 640, height: 320))
        XCTAssertEqual(page.zoomScale, 0.75)
        XCTAssertEqual(page.imageView.frame, CGRect(x: 0, y: 40, width: 480, height: 240))
        XCTAssertEqual(page.contentOffset, .zero)
    }

    func testInitialEmptyViewportCanBeResized() {
        let page = SKZoomingScrollView(frame: .zero)
        page.displayImage(image(320, 960))
        XCTAssertTrue(page.zoomScale.isFinite && page.zoomScale > 0)
        page.frame = viewport
        page.setMaxMinZoomScalesForCurrentBounds()
        page.layoutIfNeeded()
        XCTAssertEqual(page.imageView.frame, CGRect(x: 80, y: 0, width: 160, height: 480))
    }
}
