import CoreGraphics
import Foundation

/// Pure geometry engine for Winamp-style 0pt magnetic window snapping, docked cluster
/// connectivity, Shade mode vertical reflow, and 25×29 playlist tiled resizing.
public enum WindowDockingGeometry {
    /// Snaps a dragged window's proposed origin to peer window edges (0pt gap) and screen edges.
    /// Coordinates are in macOS screen space (bottom-left origin).
    public static func snappedOrigin(
        proposedOrigin: CGPoint,
        size: CGSize,
        peers: [CGRect],
        screenVisibleFrame: CGRect?,
        threshold: CGFloat = 10.0
    ) -> CGPoint {
        var x = proposedOrigin.x
        var y = proposedOrigin.y

        var bestDX: CGFloat = threshold + 1
        var bestDY: CGFloat = threshold + 1

        func considerX(_ candidate: CGFloat) {
            let delta = abs(candidate - proposedOrigin.x)
            if delta <= threshold, delta < bestDX {
                bestDX = delta
                x = candidate
            }
        }

        func considerY(_ candidate: CGFloat) {
            let delta = abs(candidate - proposedOrigin.y)
            if delta <= threshold, delta < bestDY {
                bestDY = delta
                y = candidate
            }
        }

        let proposedRect = CGRect(origin: proposedOrigin, size: size)

        for peer in peers {
            let verticallyNear = (proposedRect.maxY >= peer.minY - threshold) && (proposedRect.minY <= peer.maxY + threshold)
            let horizontallyNear = (proposedRect.maxX >= peer.minX - threshold) && (proposedRect.minX <= peer.maxX + threshold)

            if verticallyNear {
                // Edge-to-edge horizontal dock (0pt gap)
                considerX(peer.maxX)             // my left to peer right
                considerX(peer.minX - size.width) // my right to peer left
                // Shared vertical edges when stacked
                considerX(peer.minX)             // align left edges
                considerX(peer.maxX - size.width) // align right edges
            }

            if horizontallyNear {
                // Edge-to-edge vertical dock (0pt gap)
                considerY(peer.minY - size.height) // my top to peer bottom (stacked below)
                considerY(peer.maxY)               // my bottom to peer top (stacked above)
                // Shared horizontal edges when side-by-side
                considerY(peer.maxY - size.height) // align top edges
                considerY(peer.minY)               // align bottom edges
            }
        }

        if let screen = screenVisibleFrame {
            considerX(screen.minX)
            considerX(screen.maxX - size.width)
            considerY(screen.minY)
            considerY(screen.maxY - size.height)
        }

        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// Computes all window IDs transitively touching `rootID` within `tolerance` points
    /// (shared edge or 0pt abutment), so moving Main Player moves the whole docked cluster.
    public static func connectedCluster(
        from rootID: String,
        rects: [String: CGRect],
        tolerance: CGFloat = 2.0
    ) -> Set<String> {
        guard rects[rootID] != nil else { return [] }
        var visited: Set<String> = [rootID]
        var queue: [String] = [rootID]

        while !queue.isEmpty {
            let currentID = queue.removeFirst()
            guard let currentRect = rects[currentID] else { continue }
            for (candidateID, candidateRect) in rects where !visited.contains(candidateID) {
                if Self.areTouching(currentRect, candidateRect, tolerance: tolerance) {
                    visited.insert(candidateID)
                    queue.append(candidateID)
                }
            }
        }
        return visited
    }

    public static func areTouching(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 2.0) -> Bool {
        let horizOverlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let vertOverlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)

        // Stacked vertically (touching top/bottom edge with horizontal overlap)
        let touchingVertically = (abs(a.minY - b.maxY) <= tolerance || abs(b.minY - a.maxY) <= tolerance)
            && horizOverlap >= 8.0
        // Side-by-side horizontally (touching left/right edge with vertical overlap)
        let touchingHorizontally = (abs(a.maxX - b.minX) <= tolerance || abs(b.maxX - a.minX) <= tolerance)
            && vertOverlap >= 8.0

        return touchingVertically || touchingHorizontally
    }

    /// Computes updated origins for windows docked directly below `changedID` when its height
    /// changes (e.g. toggling Shade mode `116 -> 14` or `14 -> 116`) while keeping its top edge fixed.
    /// In macOS bottom-left coordinates, shrinking height raises `minY`, so docked windows below
    /// move UP by `oldRect.height - newHeight`.
    public static func reflowOriginsAfterHeightChange(
        changedID: String,
        oldRect: CGRect,
        newHeight: CGFloat,
        allRects: [String: CGRect],
        tolerance: CGFloat = 2.0
    ) -> [String: CGPoint] {
        let deltaY = oldRect.height - newHeight
        guard abs(deltaY) > 0.5 else { return [:] }

        // Traverse strictly downward through vertically stacked neighbors below `changedID`.
        var updates: [String: CGPoint] = [:]
        var frontier: [CGRect] = [oldRect]
        var visited: Set<String> = [changedID]

        while !frontier.isEmpty {
            let parent = frontier.removeFirst()
            for (id, rect) in allRects where !visited.contains(id) {
                let horizOverlap = min(parent.maxX, rect.maxX) - max(parent.minX, rect.minX)
                let isDirectlyBelow = abs(rect.maxY - parent.minY) <= tolerance && horizOverlap >= 12.0
                if isDirectlyBelow {
                    visited.insert(id)
                    updates[id] = CGPoint(x: rect.minX, y: (rect.minY + deltaY).rounded())
                    frontier.append(rect)
                }
            }
        }

        return updates
    }

    /// Snaps a raw Playlist Editor size to classic Winamp `25×29` tile increments (`275 + 25k` × `116 + 29m`).
    public static func snapPlaylistSize(
        _ proposed: CGSize,
        minWidth: CGFloat = 275,
        minHeight: CGFloat = 116,
        stepX: CGFloat = 25,
        stepY: CGFloat = 29
    ) -> CGSize {
        let k = max(0, ((proposed.width - minWidth) / stepX).rounded())
        let m = max(0, ((proposed.height - minHeight) / stepY).rounded())
        return CGSize(width: minWidth + k * stepX, height: minHeight + m * stepY)
    }
}
