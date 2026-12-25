//
//  SKZoomingScrollView.swift
//  SKViewExample
//
//  Created by suzuki_keihsi on 2015/10/01.
//  Copyright © 2015 suzuki_keishi. All rights reserved.
//

import AVKit
import PhotosUI
import UIKit

open class SKZoomingScrollView: UIScrollView {
    var captionView: SKCaptionView?
    var photo: SKPhotoProtocol? {
        didSet {
            imageView.image = nil
            photo?.progressChanged = {[weak self] p in
                DispatchQueue.main.async {
                    guard let self = self, self.photo === p else {
                        return
                    }
                    self.indicatorView.progress = p.progress
                    self.updatePlayButton()
                    guard (p as? SKPhotoMediaProtocol)?.mediaType ?? .image == .image else {
                        return
                    }
                    if self.playerLayer == nil,
                       self.livePhotoView == nil,
                       let image = p.underlyingImage {
                        self.displayImage(image)
                    }
                }
            }
            if let _ = photo?.underlyingImage,
               (photo as? SKPhotoMediaProtocol)?.mediaType ?? .image == .image {
                displayImage(complete: true)
                return
            }
            if let _ = photo {
                displayImage(complete: false)
            }
        }
    }
    public var progress: Double = 0{
        didSet{
            indicatorView.progress = progress
        }
    }
    
    fileprivate weak var browser: SKPhotoBrowser?
    
    fileprivate(set) var imageView: SKDetectingImageView!
    fileprivate var tapView: SKDetectingView!
    fileprivate var indicatorView: SKProgressMaskView!
    fileprivate var player: AVPlayer?
    fileprivate var playerLayer: AVPlayerLayer?
    fileprivate var livePhotoView: UIView?
    fileprivate var playerEndObserver: NSObjectProtocol?
    fileprivate var playerTimeObserver: Any?
    fileprivate var isMediaPlaying = false

    var shouldShowMediaPlayButton: Bool {
        return (player != nil || livePhotoView != nil) && (photo?.progress ?? 0) >= 1
    }

    var shouldShowVideoControls: Bool {
        return player != nil && (photo?.progress ?? 0) >= 1
    }

    var shouldToggleVideoPlaybackOnTap: Bool {
        return player != nil && (photo?.progress ?? 0) >= 1
    }

    var shouldShowLivePhotoBadge: Bool {
        return livePhotoView != nil
    }

    var mediaIsPlaying: Bool {
        return isMediaPlaying
    }

    var videoPlaybackProgress: CGFloat {
        guard let player = player else {
            return 0
        }
        let duration = player.currentItem?.duration.seconds ?? 0
        guard duration.isFinite, duration > 0 else {
            return 0
        }
        let current = player.currentTime().seconds
        guard current.isFinite else {
            return 0
        }
        return CGFloat(min(max(current / duration, 0), 1))
    }
    
    required public init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setup()
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    
    convenience init(frame: CGRect, browser: SKPhotoBrowser) {
        self.init(frame: frame)
        self.browser = browser
        setup()
    }
    
    deinit {
        browser = nil
    }
    
    func setup() {
        // tap
        tapView = SKDetectingView(frame: bounds)
        tapView.delegate = self
        tapView.backgroundColor = .clear
        tapView.autoresizingMask = [.flexibleHeight, .flexibleWidth]
        addSubview(tapView)
        
        // image
        imageView = SKDetectingImageView(frame: frame)
        imageView.delegate = self
        imageView.contentMode = .bottom
        imageView.backgroundColor = .clear
        imageView.clipsToBounds = true
        addSubview(imageView)
        
        // indicator
        indicatorView = SKProgressMaskView(frame: frame)
        addSubview(indicatorView)

        // self
        backgroundColor = .clear
        delegate = self
        showsHorizontalScrollIndicator = SKPhotoBrowserOptions.displayHorizontalScrollIndicator
        showsVerticalScrollIndicator = SKPhotoBrowserOptions.displayVerticalScrollIndicator
        if #available(iOS 11.0, *) {
            contentInsetAdjustmentBehavior = .never
        }
        autoresizingMask = [.flexibleWidth, .flexibleTopMargin, .flexibleBottomMargin, .flexibleRightMargin, .flexibleLeftMargin]
    }
    
    // MARK: - override
    
    open override func layoutSubviews() {
        tapView.frame = bounds
        indicatorView.frame = bounds
        
        super.layoutSubviews()
        
        centerImageView()
        playerLayer?.frame = imageView.bounds
        livePhotoView?.frame = imageView.bounds
    }

    private func centerImageView() {
        // UIScrollView owns the zoom transform. Assigning frame while it is
        // non-identity makes UIKit derive new bounds from the transformed size.
        let size = imageView.bounds.size
        let width = size.width * zoomScale
        let height = size.height * zoomScale
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              isUsableSize(bounds.size) else { return }

        let center = CGPoint(
            x: max(0, floor((bounds.width - width) / 2)) + width / 2,
            y: max(0, floor((bounds.height - height) / 2)) + height / 2 + hiddenToolbarVerticalOffset()
        )
        if imageView.center != center {
            imageView.center = center
        }
    }

    private func isUsableSize(_ size: CGSize) -> Bool {
        return size.width.isFinite && size.width > 0 && size.height.isFinite && size.height > 0
    }

    private func resetZoom() {
        minimumZoomScale = 1
        maximumZoomScale = 1
        zoomScale = 1
    }

    private func configureImageSize(_ size: CGSize) {
        guard isUsableSize(size) else { return }
        resetZoom()
        imageView.bounds = CGRect(origin: .zero, size: size)
        imageView.center = CGPoint(x: size.width / 2, y: size.height / 2)
        contentSize = size
        setMaxMinZoomScalesForCurrentBounds()
    }

    open func setMaxMinZoomScalesForCurrentBounds() {
        guard let imageSize = imageView?.bounds.size,
              isUsableSize(imageSize), isUsableSize(bounds.size) else { return }

        var minScale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let maxScale: CGFloat
        let scale = max(SKMesurement.screenScale, 2.0)
        let deviceScreenWidth = SKMesurement.screenWidth * scale
        let deviceScreenHeight = SKMesurement.screenHeight * scale

        if SKPhotoBrowserOptions.longPhotoWidthMatchScreen && imageSize.height >= imageSize.width {
            minScale = 1.0
            maxScale = 2.5
        } else if imageSize.width < deviceScreenWidth {
            let dimension = UIApplication.shared.statusBarOrientation.isPortrait ? deviceScreenHeight : deviceScreenWidth
            maxScale = dimension / imageSize.width
        } else {
            maxScale = imageSize.width > deviceScreenWidth ? 1.0 : 2.5
        }

        guard minScale.isFinite, minScale > 0, maxScale.isFinite, maxScale > 0 else { return }
        maximumZoomScale = max(maxScale, minScale)
        minimumZoomScale = minScale
        zoomScale = minScale
        setNeedsLayout()
    }

    open func prepareForReuse() {
        pause()
        clearMediaViews()
        updatePlayButton(hidden: true)
        updateLivePhotoBadge(hidden: true)
        photo = nil
        if captionView != nil {
            captionView?.removeFromSuperview()
            captionView = nil
        }
    }
    
    open func displayImage(_ image: UIImage) {
        var size = image.size
        guard isUsableSize(size) else { return }
        if SKPhotoBrowserOptions.longPhotoWidthMatchScreen && size.height >= size.width {
            let width = SKMesurement.screenWidth
            size = CGSize(width: width, height: width / size.width * size.height)
            guard isUsableSize(size) else { return }
        }

        clearMediaViews()
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        updatePlayButton(hidden: true)
        updateLivePhotoBadge(hidden: true)
        configureImageSize(size)
    }

    // MARK: - image
    open func displayImage(complete flag: Bool) {
        clearMediaViews()
        resetZoom()
        
        if !flag {
            indicatorView.progress = 1
            photo?.loadUnderlyingImageAndNotify()
        } else {
            indicatorView.progress = photo?.progress ?? 0
        }
        
        if !displayMediaIfPossible() {
            if let image = photo?.underlyingImage {
                displayImage(image)
            } else {
                // change contentSize will reset contentOffset, so only set the contentsize zero when the image is nil
                contentSize = CGSize.zero
            }
        }
        setNeedsLayout()
    }
    
    open func displayImageFailure() {
        photo?.progress = 1
        indicatorView.progress = 1
    }

    open func play() {
        if #available(iOS 9.1, *), let livePhotoView = livePhotoView as? PHLivePhotoView {
            livePhotoView.startPlayback(with: .full)
            isMediaPlaying = true
            updatePlayButton()
            return
        }
        player?.play()
        isMediaPlaying = true
        updatePlayButton()
        updateVideoControls()
    }

    open func pause() {
        if #available(iOS 9.1, *), let livePhotoView = livePhotoView as? PHLivePhotoView {
            livePhotoView.stopPlayback()
        }
        player?.pause()
        isMediaPlaying = false
        updatePlayButton()
        updateVideoControls()
    }

    func toggleMediaPlayback() {
        togglePlayback()
    }

    @objc func togglePlayback() {
        if isMediaPlaying {
            pause()
        } else {
            play()
        }
        browser?.hideControlsAfterDelay()
    }

    func seekVideo(to progress: CGFloat) {
        guard let player = player else {
            return
        }
        let duration = player.currentItem?.duration.seconds ?? 0
        guard duration.isFinite, duration > 0 else {
            return
        }
        let clampedProgress = min(max(progress, 0), 1)
        let time = CMTime(seconds: duration * Double(clampedProgress), preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self else { return }
            self.updateVideoControls()
        }
    }
    
    // MARK: - handle tap
    open func handleDoubleTap(_ touchPoint: CGPoint) {
        if let browser = browser {
            NSObject.cancelPreviousPerformRequests(withTarget: browser)
        }
        
        if zoomScale > minimumZoomScale {
            // zoom out
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            // zoom in
            // I think that the result should be the same after double touch or pinch
            /* var newZoom: CGFloat = zoomScale * 3.13
             if newZoom >= maximumZoomScale {
             newZoom = maximumZoomScale
             }
             */
            let zoomRect = zoomRectForScrollViewWith(maximumZoomScale, touchPoint: touchPoint)
            zoom(to: zoomRect, animated: true)
        }
        
        // delay control
        browser?.hideControlsAfterDelay()
    }
}

// MARK: - UIScrollViewDelegate

extension SKZoomingScrollView: UIScrollViewDelegate {
    public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return imageView
    }
    
    public func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        browser?.cancelControlHiding()
    }
    
    public func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImageView()
    }
}

// MARK: - SKDetectingImageViewDelegate

extension SKZoomingScrollView: SKDetectingViewDelegate {
    func handleSingleTap(_ view: UIView, touch: UITouch) {
        guard let browser = browser else {
            return
        }
        if shouldToggleVideoPlaybackOnTap {
            togglePlayback()
            return
        }
        guard SKPhotoBrowserOptions.enableZoomBlackArea == true else {
            return
        }
        
        if browser.areControlsHidden() == false && SKPhotoBrowserOptions.enableSingleTapDismiss == true {
            browser.determineAndClose()
        } else {
            browser.toggleControls()
        }
    }
    
    func handleDoubleTap(_ view: UIView, touch: UITouch) {
        if SKPhotoBrowserOptions.enableZoomBlackArea == true {
            let needPoint = getViewFramePercent(view, touch: touch)
            handleDoubleTap(needPoint)
        }
    }
}

// MARK: - SKDetectingImageViewDelegate

extension SKZoomingScrollView: SKDetectingImageViewDelegate {
    func handleImageViewSingleTap(_ touchPoint: CGPoint) {
        guard let browser = browser else {
            return
        }
        if shouldToggleVideoPlaybackOnTap {
            togglePlayback()
            return
        }
        if SKPhotoBrowserOptions.enableSingleTapDismiss {
            browser.determineAndClose()
        } else {
            browser.toggleControls()
        }
    }
    
    func handleImageViewDoubleTap(_ touchPoint: CGPoint) {
        handleDoubleTap(touchPoint)
    }
}

@available(iOS 9.1, *)
extension SKZoomingScrollView: PHLivePhotoViewDelegate {
    public func livePhotoView(_ livePhotoView: PHLivePhotoView, didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle) {
        isMediaPlaying = false
        updatePlayButton()
    }
}

private extension SKZoomingScrollView {
    func displayMediaIfPossible() -> Bool {
        guard let mediaPhoto = photo as? SKPhotoMediaProtocol else {
            return false
        }

        switch mediaPhoto.mediaType {
        case .image:
            return false
        case .video:
            guard (photo?.progress ?? 0) >= 1 else {
                return false
            }
            guard let videoURL = mediaPhoto.videoURL else {
                return false
            }
            configureMediaFrame()
            imageView.image = nil
            imageView.contentMode = .scaleAspectFit

            let player = AVPlayer(url: videoURL)
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            layer.frame = imageView.bounds
            imageView.layer.addSublayer(layer)

            self.player = player
            self.playerLayer = layer
            isMediaPlaying = false
            updateVideoControls()
            addPlayerTimeObserver(to: player)
            updateLivePhotoBadge(hidden: true)
            playerEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main) { [weak self] _ in
                    self?.resetVideoPlaybackToBeginning()
                }
            updatePlayButton(hidden: false)
            updateVideoControls()
            if isCurrentDisplayedPage() {
                play()
            }
            return true
        case .livePhoto:
            guard (photo?.progress ?? 0) >= 1 else {
                return false
            }
            guard #available(iOS 9.1, *), let livePhoto = mediaPhoto.livePhoto else {
                return false
            }
            configureMediaFrame()
            imageView.image = nil

            let liveView = PHLivePhotoView(frame: imageView.bounds)
            liveView.livePhoto = livePhoto
            liveView.contentMode = .scaleAspectFit
            liveView.clipsToBounds = true
            liveView.delegate = self
            imageView.addSubview(liveView)

            livePhotoView = liveView
            isMediaPlaying = false
            updatePlayButton(hidden: false)
            updateLivePhotoBadge(hidden: false)
            return true
        }
    }

    func configureMediaFrame() {
        var size = bounds.size
        if let imageSize = photo?.underlyingImage?.size, isUsableSize(imageSize) {
            size = imageSize
        }
        if !isUsableSize(size) {
            size = CGSize(width: SKMesurement.screenWidth, height: SKMesurement.screenHeight)
        }

        configureImageSize(size)
    }

    func clearMediaViews() {
        if let playerEndObserver = playerEndObserver {
            NotificationCenter.default.removeObserver(playerEndObserver)
            self.playerEndObserver = nil
        }
        removePlayerTimeObserver()
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        player?.pause()
        player = nil
        isMediaPlaying = false
        if #available(iOS 9.1, *), let livePhotoView = livePhotoView as? PHLivePhotoView {
            livePhotoView.stopPlayback()
        }
        livePhotoView?.removeFromSuperview()
        livePhotoView = nil
        updatePlayButton(hidden: true)
        updateLivePhotoBadge(hidden: true)
        updateVideoControls()
    }

    func updatePlayButton(hidden: Bool? = nil) {
        browser?.refreshMediaControls(for: self)
    }

    func updateLivePhotoBadge(hidden: Bool) {
        browser?.refreshMediaControls(for: self)
    }

    func updateVideoControls() {
        browser?.refreshMediaControls(for: self)
    }

    func addPlayerTimeObserver(to player: AVPlayer) {
        removePlayerTimeObserver()
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        playerTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            self?.updateVideoControls()
        }
    }

    func removePlayerTimeObserver() {
        if let playerTimeObserver = playerTimeObserver {
            player?.removeTimeObserver(playerTimeObserver)
            self.playerTimeObserver = nil
        }
    }

    func resetVideoPlaybackToBeginning() {
        guard let player = player else {
            return
        }
        isMediaPlaying = false
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self else { return }
            self.player?.pause()
            self.isMediaPlaying = false
            self.updatePlayButton()
            self.updateVideoControls()
        }
    }

    func isCurrentDisplayedPage() -> Bool {
        guard let browser = browser else {
            return false
        }
        return self === browser.pageDisplayedAtIndex(browser.currentPageIndex)
    }

    func getViewFramePercent(_ view: UIView, touch: UITouch) -> CGPoint {
        let oneWidthViewPercent = view.bounds.width / 100
        let viewTouchPoint = touch.location(in: view)
        let viewWidthTouch = viewTouchPoint.x
        let viewPercentTouch = viewWidthTouch / oneWidthViewPercent
        let photoWidth = imageView.bounds.width
        let onePhotoPercent = photoWidth / 100
        let needPoint = viewPercentTouch * onePhotoPercent
        
        var Y: CGFloat!
        
        if viewTouchPoint.y < view.bounds.height / 2 {
            Y = 0
        } else {
            Y = imageView.bounds.height
        }
        let allPoint = CGPoint(x: needPoint, y: Y)
        return allPoint
    }
    
    func zoomRectForScrollViewWith(_ scale: CGFloat, touchPoint: CGPoint) -> CGRect {
        let w = frame.size.width / scale
        let h = frame.size.height / scale
        let x = touchPoint.x - (h / max(SKMesurement.screenScale, 2.0))
        let y = touchPoint.y - (w / max(SKMesurement.screenScale, 2.0))
        
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func hiddenToolbarVerticalOffset() -> CGFloat {
        guard browser?.toolbarType == SKPhotoBrowserToolBarType.none else {
            return 0
        }
        return 12
    }
}
