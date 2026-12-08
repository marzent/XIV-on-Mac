//
//  KwehView.swift
//  XIV on Mac
//
//  Created by Chris Backas on 4/17/24.
//

import Combine
import SwiftUI

struct KwehView: View {
    private let chocoWalkTimer = Timer.publish(
        every: 0.2, on: .main, in: .common
    ).autoconnect()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var chocoWalkUnits: CGFloat = 15
    var chocoSize: CGFloat = 128
    var onTap: (() -> Void)? = nil
    @State private var chocoWalkFrame: UInt = 0
    @State private var chocoPosition: CGFloat = 0  // Leading edge of the bird, from the left of the pen
    @State private var chocoFacing: Bool = true  // false = left, true = right

    var body: some View {
        GeometryReader { geometry in
            let fence = max(0, geometry.size.width - chocoSize)
            Image(
                nsImage: NSImage(
                    named: chocoWalkFrame == 0 ? "ChocoboWalk1" : "ChocoboWalk2"
                )!
            )
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: chocoSize, height: chocoSize)
            // The artwork faces left
            .scaleEffect(x: chocoFacing ? -1 : 1, y: 1)
            .contentShape(Rectangle())
            .onTapGesture { onTap?() }
            .accessibilityElement()
            .accessibilityLabel("Chocobo")
            .accessibilityAddTraits(.isButton)
            .offset(
                x: min(chocoPosition, fence),
                y: max(0, geometry.size.height - chocoSize)
            )
            .onReceive(self.chocoWalkTimer) { _ in
                guard !reduceMotion else { return }
                walk(fence: fence)
            }
        }
        .frame(minHeight: chocoSize)
    }

    private func walk(fence: CGFloat) {
        chocoWalkFrame = (chocoWalkFrame + 1) % 2
        // The pen may have shrunk since the last step.
        chocoPosition = min(chocoPosition, fence)

        // Turn around if we've hit a boundary
        if chocoFacing && chocoPosition >= fence {
            chocoFacing = false
            return
        } else if !chocoFacing && chocoPosition <= 0 {
            chocoFacing = true
            return
        }
        chocoPosition =
            chocoFacing
            ? min(fence, chocoPosition + chocoWalkUnits)
            : max(0, chocoPosition - chocoWalkUnits)
    }
}

#Preview {
    KwehView().frame(width: 600)
}
