//
//  AnimatedImageView.swift
//  Quire
//
//  Plays an animated GIF (or animated PNG) in an entry. `Image(uiImage:)`
//  shows only a GIF's first frame; this decodes the frames with ImageIO
//  (Models/AnimatedImage.swift), no larger than the page shows them, and
//  steps through them on a TimelineView at each frame's own delay.
//
//  Reduce Motion: it shows the first frame, still, with a Play button; Play
//  runs it, Pause stops it. Otherwise it plays on its own while on screen,
//  and once a GIF that plays a set number of times has finished, Play runs
//  it again. An ink-only image is drawn in `tint` frame by frame.
//

import SwiftUI
import ImageIO

/// Loads the frames off the main thread, then plays them.
struct AnimatedImageView: View {
    let url: URL
    /// The longest edge, in pixels, worth decoding to.
    var maxPixel: Int
    var label: String = "Animated image"
    /// Ink for an ink-only image.
    var tint: Color = .primary
    /// Its second ink (the red plate), when there is one: the theme's accent.
    var spot: Color? = nil
    var buttonFont: Font = .callout.weight(.semibold)

    private enum Loaded { case waiting, frames(AnimatedFrames), still }
    @State private var loaded = Loaded.waiting

    var body: some View {
        Group {
            switch loaded {
            case .frames(let frames):
                AnimatedFramesView(frames: frames, label: label, ink: MediaTraits.of(url).ink,
                                   tint: tint, spot: spot, buttonFont: buttonFont)
            case .still:
                // Couldn't decode as an animation: the first frame, as before.
                if let image = RowThumbnail.load(url, side: maxPixel) {
                    let ink = MediaTraits.of(url).ink && spot != nil
                    (ink ? image.renderingMode(.original) : image).resizable().scaledToFit().foregroundStyle(tint)
                        .qTwoInk(ink, ink: tint, spot: spot ?? tint)
                        .accessibilityLabel(label)
                }
            case .waiting:
                Color.clear.aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .task(id: url) {
            let url = url, side = maxPixel
            let frames = await Task.detached(priority: .userInitiated) {
                AnimatedImage.decode(url: url, maxPixel: side)
            }.value
            guard !Task.isCancelled else { return }
            loaded = frames.map(Loaded.frames) ?? .still
        }
    }
}

/// Decoded frames, played.
struct AnimatedFramesView: View {
    let frames: AnimatedFrames
    var label: String = "Animated image"
    /// Ink only: each frame drawn as a template in `tint`, or with `spot` in two
    /// inks (black → `tint`, red → `spot`), frame by frame.
    var ink = false
    var tint: Color = .primary
    var spot: Color? = nil
    var buttonFont: Font = .callout.weight(.semibold)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set by Play / Pause; until then Reduce Motion decides.
    @State private var chosen: Bool?
    @State private var onScreen = false
    /// When the current run started, and where a pause left it.
    @State private var start = Date()
    @State private var pausedAt: TimeInterval = 0
    /// A GIF that plays a set number of times has played them all.
    @State private var ended = false

    private var wantsPlay: Bool { chosen ?? !reduceMotion }
    private var playing: Bool { onScreen && wantsPlay && !ended }
    private var total: TimeInterval { frames.duration * Double(frames.loopCount) }

    var body: some View {
        TimelineView(.animation(minimumInterval: max(frames.shortestDelay, 1.0 / 60), paused: !playing)) { context in
            let elapsed = playing ? context.date.timeIntervalSince(start) : ended ? total : pausedAt
            frame(frames.frameIndex(at: elapsed))
                .overlay(alignment: .bottomLeading) {
                    if reduceMotion || ended || !wantsPlay { control(elapsed: elapsed) }
                }
        }
        .onAppear { onScreen = true; start = Date().addingTimeInterval(-pausedAt) }
        .onDisappear { onScreen = false }
        // Stops the clock once a finite GIF has played out, resting on its last frame.
        .task(id: start) {
            guard frames.loopCount > 0, total > 0 else { return }
            let left = total - Date().timeIntervalSince(start)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled, playing, Date().timeIntervalSince(start) >= total else { return }
            ended = true
        }
    }

    private func frame(_ i: Int) -> some View {
        let image = Image(frames.frames[i], scale: 1, label: Text(label))
        let twoInk = ink && spot != nil
        return (twoInk ? image.renderingMode(.original) : ink ? image.renderingMode(.template) : image)
            .resizable().scaledToFit()
            .foregroundStyle(tint)
            .qTwoInk(twoInk, ink: tint, spot: spot ?? tint)
    }

    /// Play / Pause: an icon with its word, a 44-point target, square edges.
    private func control(elapsed: TimeInterval) -> some View {
        let running = playing
        return Button {
            if running {
                pausedAt = elapsed
                chosen = false
            } else {
                // From where it paused; from the top once it has played out.
                if ended { pausedAt = 0; ended = false }
                start = Date().addingTimeInterval(-pausedAt)
                chosen = true
            }
        } label: {
            Label(running ? "Pause" : "Play", systemImage: running ? "pause.fill" : "play.fill")
                .font(buttonFont)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(Color.black.opacity(0.6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel(running ? "Pause animation" : "Play animation")
        .help(running ? "Pause the animation" : "Play the animation")
    }
}

extension View {
    /// An ink-only image in two inks (`Views/TwoInk.metal`): its black in `ink`,
    /// its red in `spot`, the paper left clear. Pass the image unshaded
    /// (`.renderingMode(.original)`); a template has lost its colours.
    @ViewBuilder func qTwoInk(_ on: Bool, ink: Color, spot: Color) -> some View {
        if on {
            colorEffect(ShaderLibrary.quireTwoInk(.color(ink), .color(spot)))
        } else {
            self
        }
    }
}
