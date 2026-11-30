//
//  SidebarMaterial.swift
//  Super Simple Reference Manager
//
//  Created by Lachlan Lau on 23/9/2026.
//


// SidebarMaterial.swift

import SwiftUI
import AppKit

// sidebar vibrancy for views that are not inside a sidebar list (inspector column and the pinned Recently Deleted footer)
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.alphaValue = 0
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
