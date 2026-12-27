import Foundation

public enum DockEdge: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case top
    case bottom
    case left
    case right

    public var id: String { rawValue }
}

public struct EdgePoint: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct EdgeRect: Equatable, Codable, Sendable {
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double

    public init(minX: Double, minY: Double, width: Double, height: Double) {
        self.minX = minX
        self.minY = minY
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public var maxX: Double { minX + width }
    public var maxY: Double { minY + height }
    public var midX: Double { minX + width / 2.0 }
    public var midY: Double { minY + height / 2.0 }
    public var center: EdgePoint { EdgePoint(x: midX, y: midY) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func contains(_ point: EdgePoint) -> Bool {
        guard !isEmpty else { return false }
        return point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func intersects(_ other: EdgeRect) -> Bool {
        guard !isEmpty && !other.isEmpty else { return false }
        return minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
    }

    public func intersection(_ other: EdgeRect) -> EdgeRect {
        let x0 = max(minX, other.minX)
        let y0 = max(minY, other.minY)
        let x1 = min(maxX, other.maxX)
        let y1 = min(maxY, other.maxY)
        guard x1 > x0 && y1 > y0 else {
            return EdgeRect(minX: x0, minY: y0, width: 0, height: 0)
        }
        return EdgeRect(minX: x0, minY: y0, width: x1 - x0, height: y1 - y0)
    }

    public func expandedBy(dx: Double, dy: Double) -> EdgeRect {
        EdgeRect(minX: minX - dx, minY: minY - dy, width: width + dx * 2.0, height: height + dy * 2.0)
    }
}

public struct ScreenBounds: Equatable, Sendable {
    public let frame: EdgeRect
    public let visibleFrame: EdgeRect

    public init(frame: EdgeRect, visibleFrame: EdgeRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public enum EdgeDrawerPhase: Equatable, Sendable {
    case floating
    case dragging(previewEdge: DockEdge?, previewScreenIndex: Int?)
    case dockedCollapsed(edge: DockEdge, needsArmReset: Bool)
    case dockedExpanded(edge: DockEdge, pinnedUntil: Double?)
}

public enum EdgeDrawerAction: Equatable, Sendable {
    case none
    case expand
    case collapse
    case scheduleCheck(after: Double)
}

public enum EdgeDragEndOutcome: Equatable, Sendable {
    case floating(origin: EdgePoint)
    case docked(edge: DockEdge, expandedOrigin: EdgePoint, screenIndex: Int)
}

public enum EdgeDrawerGeometry {
    public static let exposedLip: Double = 14.0
    public static let openGap: Double = 6.0
    public static let dockSnapThreshold: Double = 3.0
    public static let maxDragOvershoot: Double = 18.0
    public static let lipTriggerInset: Double = 4.0
    public static let outerTriggerBand: Double = 4.0
    public static let triggerSpanPad: Double = 8.0
    public static let keepOpenHalo: Double = 24.0
    public static let lipHoverOpenDelay: Double = 0.03
    public static let outerEdgeHoverOpenDelay: Double = 0.07
    public static let hoverCloseDelay: Double = 0.35
    public static let alarmRevealDuration: Double = 4.0
    public static let collapsedScrollBlockProgress: Double = 0.35

    private static let screenSeamTolerance: Double = 2.0
    private static let screenOverlapMargin: Double = 8.0
    private static let cornerTieEpsilon: Double = 1.0

    public static func openInset(for edge: DockEdge) -> Double {
        switch edge {
        case .top:
            return WidgetSizePreset.plungerHeadroom + openGap
        case .bottom, .left, .right:
            return openGap
        }
    }

    public static func slideDistance(for edge: DockEdge, preset: WidgetSizePreset) -> Double {
        openInset(for: edge) + preset.chassisSize - exposedLip
    }

    public static func initialCollapseProgress(
        from currentPanelOrigin: EdgePoint,
        expandedOrigin: EdgePoint,
        edge: DockEdge,
        preset: WidgetSizePreset
    ) -> Double {
        let dist = slideDistance(for: edge, preset: preset)
        guard dist > 0 else { return 0.0 }
        let delta: Double
        switch edge {
        case .left:   delta = expandedOrigin.x - currentPanelOrigin.x
        case .right:  delta = currentPanelOrigin.x - expandedOrigin.x
        case .bottom: delta = expandedOrigin.y - currentPanelOrigin.y
        case .top:    delta = currentPanelOrigin.y - expandedOrigin.y
        }
        return max(0.0, min(0.95, delta / dist))
    }

    public static func chassisRect(panelOrigin: EdgePoint, preset: WidgetSizePreset) -> EdgeRect {
        EdgeRect(
            minX: panelOrigin.x + WidgetSizePreset.horizontalPadding,
            minY: panelOrigin.y + WidgetSizePreset.bottomPadding,
            width: preset.chassisSize,
            height: preset.chassisSize
        )
    }

    public static func panelOrigin(forChassisOrigin chassisOrigin: EdgePoint, preset: WidgetSizePreset) -> EdgePoint {
        EdgePoint(
            x: chassisOrigin.x - WidgetSizePreset.horizontalPadding,
            y: chassisOrigin.y - WidgetSizePreset.bottomPadding
        )
    }

    /// Top wall tracks `visibleFrame.maxY` because the macOS Menu Bar spans full width;
    /// left, right, and bottom track `frame` so empty wallpaper beside a centered Dock never clips in mid-air.
    public static func dockWallCoordinate(for edge: DockEdge, screen: ScreenBounds) -> Double {
        switch edge {
        case .left:   return screen.frame.minX
        case .right:  return screen.frame.maxX
        case .bottom: return screen.frame.minY
        case .top:    return screen.visibleFrame.maxY
        }
    }

    public static func screenIndex(for chassis: EdgeRect, in screens: [ScreenBounds]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let center = chassis.center
        if let containing = screens.firstIndex(where: { $0.frame.contains(center) }) {
            return containing
        }
        var bestOverlapIdx: Int?
        var bestOverlapArea: Double = 0
        for (idx, screen) in screens.enumerated() {
            let inter = chassis.intersection(screen.frame)
            let area = inter.width * inter.height
            if area > bestOverlapArea {
                bestOverlapArea = area
                bestOverlapIdx = idx
            }
        }
        if let bestOverlapIdx { return bestOverlapIdx }

        var nearestIdx = 0
        var nearestDistSq = Double.infinity
        for (idx, screen) in screens.enumerated() {
            let cx = max(screen.frame.minX, min(screen.frame.maxX, center.x))
            let cy = max(screen.frame.minY, min(screen.frame.maxY, center.y))
            let dx = center.x - cx
            let dy = center.y - cy
            let d2 = dx * dx + dy * dy
            if d2 < nearestDistSq {
                nearestDistSq = d2
                nearestIdx = idx
            }
        }
        return nearestIdx
    }

    public static func isEdgeOpen(
        _ edge: DockEdge,
        on screenIndex: Int,
        chassis: EdgeRect,
        screens: [ScreenBounds]
    ) -> Bool {
        guard screenIndex >= 0 && screenIndex < screens.count else { return false }
        let screen = screens[screenIndex]
        for (idx, other) in screens.enumerated() where idx != screenIndex {
            switch edge {
            case .left:
                if abs(other.frame.maxX - screen.frame.minX) <= screenSeamTolerance,
                   other.frame.maxY > chassis.minY + screenOverlapMargin,
                   other.frame.minY < chassis.maxY - screenOverlapMargin {
                    return false
                }
            case .right:
                if abs(other.frame.minX - screen.frame.maxX) <= screenSeamTolerance,
                   other.frame.maxY > chassis.minY + screenOverlapMargin,
                   other.frame.minY < chassis.maxY - screenOverlapMargin {
                    return false
                }
            case .bottom:
                if abs(other.frame.maxY - screen.frame.minY) <= screenSeamTolerance,
                   other.frame.maxX > chassis.minX + screenOverlapMargin,
                   other.frame.minX < chassis.maxX - screenOverlapMargin {
                    return false
                }
            case .top:
                if abs(other.frame.minY - screen.frame.maxY) <= screenSeamTolerance,
                   other.frame.maxX > chassis.minX + screenOverlapMargin,
                   other.frame.minX < chassis.maxX - screenOverlapMargin {
                    return false
                }
            }
        }
        return true
    }

    public static func distanceToEdge(
        _ edge: DockEdge,
        chassis: EdgeRect,
        screen: ScreenBounds
    ) -> Double {
        let wall = dockWallCoordinate(for: edge, screen: screen)
        switch edge {
        case .left:   return chassis.minX - wall
        case .right:  return wall - chassis.maxX
        case .bottom: return chassis.minY - wall
        case .top:    return wall - (chassis.maxY + WidgetSizePreset.plungerHeadroom)
        }
    }

    public static func detectEdgeCandidate(
        panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds],
        currentPreview: DockEdge? = nil
    ) -> (edge: DockEdge, screenIndex: Int)? {
        let chassis = chassisRect(panelOrigin: panelOrigin, preset: preset)
        guard let idx = screenIndex(for: chassis, in: screens) else { return nil }
        let screen = screens[idx]

        var candidates: [(edge: DockEdge, penetration: Double)] = []
        for edge in DockEdge.allCases {
            guard isEdgeOpen(edge, on: idx, chassis: chassis, screens: screens) else { continue }
            let dist = distanceToEdge(edge, chassis: chassis, screen: screen)
            if dist <= dockSnapThreshold {
                candidates.append((edge, dockSnapThreshold - dist))
            }
        }
        guard !candidates.isEmpty else { return nil }

        let best = candidates.max { lhs, rhs in
            if abs(lhs.penetration - rhs.penetration) <= cornerTieEpsilon {
                if lhs.edge == currentPreview { return false }
                if rhs.edge == currentPreview { return true }
                return edgeTieRank(lhs.edge) < edgeTieRank(rhs.edge)
            }
            return lhs.penetration < rhs.penetration
        }!
        return (best.edge, idx)
    }

    private static func edgeTieRank(_ edge: DockEdge) -> Int {
        switch edge {
        case .right:  return 4
        case .left:   return 3
        case .top:    return 2
        case .bottom: return 1
        }
    }

    public static func clampDragOrigin(
        _ panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds],
        enabled: Bool = true,
        extraOvershoot: (edge: DockEdge, amount: Double)? = nil
    ) -> EdgePoint {
        let chassis = chassisRect(panelOrigin: panelOrigin, preset: preset)
        guard let idx = screenIndex(for: chassis, in: screens) else { return panelOrigin }
        let screen = screens[idx]
        let baseMax = enabled ? maxDragOvershoot : 0.0

        func overshootLimit(for edge: DockEdge) -> Double {
            if let extra = extraOvershoot, extra.edge == edge {
                return max(baseMax, extra.amount)
            }
            return baseMax
        }

        var nextX = chassis.minX
        var nextY = chassis.minY

        if isEdgeOpen(.left, on: idx, chassis: chassis, screens: screens) {
            nextX = max(screen.frame.minX - overshootLimit(for: .left), nextX)
        }
        if isEdgeOpen(.right, on: idx, chassis: chassis, screens: screens) {
            nextX = min(screen.frame.maxX - preset.chassisSize + overshootLimit(for: .right), nextX)
        }
        if isEdgeOpen(.bottom, on: idx, chassis: chassis, screens: screens) {
            nextY = max(screen.frame.minY - overshootLimit(for: .bottom), nextY)
        }
        if isEdgeOpen(.top, on: idx, chassis: chassis, screens: screens) {
            let maxChassisY = screen.visibleFrame.maxY - WidgetSizePreset.plungerHeadroom - preset.chassisSize + overshootLimit(for: .top)
            nextY = min(maxChassisY, nextY)
        }

        return self.panelOrigin(forChassisOrigin: EdgePoint(x: nextX, y: nextY), preset: preset)
    }

    public static func anchoredExpandedOrigin(
        for edge: DockEdge,
        currentPanelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screen: ScreenBounds
    ) -> EdgePoint {
        let cur = chassisRect(panelOrigin: currentPanelOrigin, preset: preset)
        let size = preset.chassisSize
        let sideInset = openGap
        let topInset = openInset(for: .top)

        let minChassisX = screen.frame.minX + sideInset
        let maxChassisX = max(minChassisX, screen.frame.maxX - sideInset - size)
        let minChassisY = screen.frame.minY + sideInset
        let maxChassisY = max(minChassisY, screen.visibleFrame.maxY - topInset - size)

        let clampedX = max(minChassisX, min(maxChassisX, cur.minX))
        let clampedY = max(minChassisY, min(maxChassisY, cur.minY))

        let targetChassis: EdgePoint
        switch edge {
        case .left:
            targetChassis = EdgePoint(x: minChassisX, y: clampedY)
        case .right:
            targetChassis = EdgePoint(x: maxChassisX, y: clampedY)
        case .bottom:
            targetChassis = EdgePoint(x: clampedX, y: minChassisY)
        case .top:
            targetChassis = EdgePoint(x: clampedX, y: maxChassisY)
        }
        return panelOrigin(forChassisOrigin: targetChassis, preset: preset)
    }

    public static func visualOffsetAppKit(
        edge: DockEdge,
        preset: WidgetSizePreset,
        collapseProgress: Double
    ) -> EdgePoint {
        let p = max(0.0, min(1.0, collapseProgress))
        let dist = slideDistance(for: edge, preset: preset) * p
        switch edge {
        case .left:   return EdgePoint(x: -dist, y: 0)
        case .right:  return EdgePoint(x: dist, y: 0)
        case .bottom: return EdgePoint(x: 0, y: -dist)
        case .top:    return EdgePoint(x: 0, y: dist)
        }
    }

    public static func visualOffsetSwiftUI(
        edge: DockEdge,
        preset: WidgetSizePreset,
        collapseProgress: Double
    ) -> EdgePoint {
        let appKit = visualOffsetAppKit(edge: edge, preset: preset, collapseProgress: collapseProgress)
        return EdgePoint(x: appKit.x, y: -appKit.y)
    }

    /// Clip rectangle in SwiftUI panel-local coordinates (top-left origin) sliced along the dock wall.
    public static func visibleClipRectSwiftUI(edge: DockEdge, preset: WidgetSizePreset) -> EdgeRect {
        let panelW = preset.panelWidth
        let panelH = preset.panelHeight
        switch edge {
        case .left:
            let wallX = WidgetSizePreset.horizontalPadding - openInset(for: .left)
            return EdgeRect(minX: wallX, minY: 0, width: panelW - wallX, height: panelH)
        case .right:
            let wallX = WidgetSizePreset.horizontalPadding + preset.chassisSize + openInset(for: .right)
            return EdgeRect(minX: 0, minY: 0, width: wallX, height: panelH)
        case .top:
            let wallY = WidgetSizePreset.topPadding + WidgetSizePreset.plungerHeadroom - openInset(for: .top)
            return EdgeRect(minX: 0, minY: wallY, width: panelW, height: panelH - wallY)
        case .bottom:
            let wallY = WidgetSizePreset.topPadding + WidgetSizePreset.plungerHeadroom + preset.chassisSize + openInset(for: .bottom)
            return EdgeRect(minX: 0, minY: 0, width: panelW, height: wallY)
        }
    }

    public static func isPointOnVisibleSideAppKit(
        x: Double,
        y: Double,
        edge: DockEdge,
        preset: WidgetSizePreset
    ) -> Bool {
        switch edge {
        case .left:
            return x >= WidgetSizePreset.horizontalPadding - openInset(for: .left)
        case .right:
            return x <= WidgetSizePreset.horizontalPadding + preset.chassisSize + openInset(for: .right)
        case .bottom:
            return y >= WidgetSizePreset.bottomPadding - openInset(for: .bottom)
        case .top:
            return y <= WidgetSizePreset.bottomPadding + preset.chassisSize + openInset(for: .top)
        }
    }

    public static func containsInteractivePoint(
        x: Double,
        y: Double,
        preset: WidgetSizePreset,
        edge: DockEdge?,
        collapseProgress: Double,
        chassisOnly: Bool
    ) -> Bool {
        let panelW = preset.panelWidth
        let panelH = preset.panelHeight
        guard let edge else {
            return chassisOnly
                ? preset.containsChassisPoint(x: x, y: y, panelWidth: panelW, panelHeight: panelH)
                : preset.containsInteractivePoint(x: x, y: y, panelWidth: panelW, panelHeight: panelH)
        }
        if chassisOnly && collapseProgress >= collapsedScrollBlockProgress {
            return false
        }
        guard isPointOnVisibleSideAppKit(x: x, y: y, edge: edge, preset: preset) else {
            return false
        }
        let offset = visualOffsetAppKit(edge: edge, preset: preset, collapseProgress: collapseProgress)
        let ux = x - offset.x
        let uy = y - offset.y
        return chassisOnly
            ? preset.containsChassisPoint(x: ux, y: uy, panelWidth: panelW, panelHeight: panelH)
            : preset.containsInteractivePoint(x: ux, y: uy, panelWidth: panelW, panelHeight: panelH)
    }

    public static func visibleChassisScreenRect(
        panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        edge: DockEdge?,
        collapseProgress: Double
    ) -> EdgeRect {
        let base = chassisRect(panelOrigin: panelOrigin, preset: preset)
        guard let edge else { return base }

        let offset = visualOffsetAppKit(edge: edge, preset: preset, collapseProgress: collapseProgress)
        let shifted = EdgeRect(
            minX: base.minX + offset.x,
            minY: base.minY + offset.y,
            width: base.width,
            height: base.height
        )
        let clip: EdgeRect
        switch edge {
        case .left:
            let wallX = base.minX - openInset(for: .left)
            clip = EdgeRect(minX: wallX, minY: shifted.minY, width: max(0, shifted.maxX - wallX), height: shifted.height)
        case .right:
            let wallX = base.maxX + openInset(for: .right)
            clip = EdgeRect(minX: shifted.minX, minY: shifted.minY, width: max(0, wallX - shifted.minX), height: shifted.height)
        case .bottom:
            let wallY = base.minY - openInset(for: .bottom)
            clip = EdgeRect(minX: shifted.minX, minY: wallY, width: shifted.width, height: max(0, shifted.maxY - wallY))
        case .top:
            let wallY = base.maxY + openInset(for: .top)
            clip = EdgeRect(minX: shifted.minX, minY: shifted.minY, width: shifted.width, height: max(0, wallY - shifted.minY))
        }
        return shifted.intersection(clip)
    }

    public static func triggerZones(
        edge: DockEdge,
        expandedPanelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screen: ScreenBounds
    ) -> (lipZone: EdgeRect, outerZone: EdgeRect) {
        let chassis = chassisRect(panelOrigin: expandedPanelOrigin, preset: preset)
        let spanMinX = chassis.minX - triggerSpanPad
        let spanMaxX = chassis.maxX + triggerSpanPad
        let spanMinY = chassis.minY - triggerSpanPad
        let spanMaxY = chassis.maxY + triggerSpanPad
        let wall = dockWallCoordinate(for: edge, screen: screen)

        switch edge {
        case .left:
            let lip = EdgeRect(
                minX: wall,
                minY: spanMinY,
                width: exposedLip + lipTriggerInset,
                height: spanMaxY - spanMinY
            )
            let outer = EdgeRect(
                minX: wall - outerTriggerBand,
                minY: spanMinY,
                width: outerTriggerBand * 2.0,
                height: spanMaxY - spanMinY
            )
            return (lip, outer)
        case .right:
            let lipWidth = exposedLip + lipTriggerInset
            let lip = EdgeRect(
                minX: wall - lipWidth,
                minY: spanMinY,
                width: lipWidth,
                height: spanMaxY - spanMinY
            )
            let outer = EdgeRect(
                minX: wall - outerTriggerBand,
                minY: spanMinY,
                width: outerTriggerBand * 2.0,
                height: spanMaxY - spanMinY
            )
            return (lip, outer)
        case .bottom:
            let lipHeight = exposedLip + WidgetSizePreset.plungerHeadroom + 2.0
            let lip = EdgeRect(
                minX: spanMinX,
                minY: wall,
                width: spanMaxX - spanMinX,
                height: lipHeight
            )
            let outer = EdgeRect(
                minX: spanMinX,
                minY: wall - outerTriggerBand,
                width: spanMaxX - spanMinX,
                height: outerTriggerBand * 2.0
            )
            return (lip, outer)
        case .top:
            let lipHeight = exposedLip + lipTriggerInset
            let lip = EdgeRect(
                minX: spanMinX,
                minY: wall - lipHeight,
                width: spanMaxX - spanMinX,
                height: lipHeight
            )
            let outerTop = max(wall + outerTriggerBand, screen.frame.maxY + outerTriggerBand)
            let outer = EdgeRect(
                minX: spanMinX,
                minY: wall,
                width: spanMaxX - spanMinX,
                height: outerTop - wall
            )
            return (lip, outer)
        }
    }

    public static func keepOpenZone(
        edge: DockEdge,
        expandedPanelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screen: ScreenBounds
    ) -> EdgeRect {
        let chassis = chassisRect(panelOrigin: expandedPanelOrigin, preset: preset)
        let envelope = EdgeRect(
            minX: chassis.minX,
            minY: chassis.minY,
            width: chassis.width,
            height: chassis.height + WidgetSizePreset.plungerHeadroom
        )
        let halo = envelope.expandedBy(dx: keepOpenHalo, dy: keepOpenHalo)
        switch edge {
        case .left:
            let minX = min(halo.minX, screen.frame.minX - outerTriggerBand)
            return EdgeRect(minX: minX, minY: halo.minY, width: halo.maxX - minX, height: halo.height)
        case .right:
            let maxX = max(halo.maxX, screen.frame.maxX + outerTriggerBand)
            return EdgeRect(minX: halo.minX, minY: halo.minY, width: maxX - halo.minX, height: halo.height)
        case .bottom:
            let minY = min(halo.minY, screen.frame.minY - outerTriggerBand)
            return EdgeRect(minX: halo.minX, minY: minY, width: halo.width, height: halo.maxY - minY)
        case .top:
            let maxY = max(halo.maxY, screen.frame.maxY + outerTriggerBand)
            return EdgeRect(minX: halo.minX, minY: halo.minY, width: halo.width, height: maxY - halo.minY)
        }
    }
}

public struct EdgeDrawerState: Equatable, Sendable {
    public private(set) var phase: EdgeDrawerPhase = .floating
    private var hoverEnterAt: Double?
    private var hoverEnterDelay: Double = 0
    private var hoverLeaveAt: Double?
    private var dragExtraOvershootEdge: DockEdge?
    private var dragExtraOvershootAmount: Double = 0

    public init() {}

    public var dockedEdge: DockEdge? {
        switch phase {
        case .dockedCollapsed(let edge, _), .dockedExpanded(let edge, _):
            return edge
        case .floating, .dragging:
            return nil
        }
    }

    public var previewEdge: DockEdge? {
        if case .dragging(let edge, _) = phase {
            return edge
        }
        return nil
    }

    public var isCollapsed: Bool {
        if case .dockedCollapsed = phase { return true }
        return false
    }

    public var isExpanded: Bool {
        if case .dockedExpanded = phase { return true }
        return false
    }

    public var isDragging: Bool {
        if case .dragging = phase { return true }
        return false
    }

    public var targetCollapseProgress: Double {
        isCollapsed ? 1.0 : 0.0
    }

    public mutating func restoreDocked(
        edge: DockEdge,
        panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds]
    ) -> (expandedOrigin: EdgePoint, restored: Bool) {
        clearHoverTimers()
        clearDragOvershoot()
        let chassis = EdgeDrawerGeometry.chassisRect(panelOrigin: panelOrigin, preset: preset)
        guard let idx = EdgeDrawerGeometry.screenIndex(for: chassis, in: screens) else {
            phase = .floating
            return (panelOrigin, false)
        }
        let anchored = EdgeDrawerGeometry.anchoredExpandedOrigin(
            for: edge,
            currentPanelOrigin: panelOrigin,
            preset: preset,
            screen: screens[idx]
        )
        let anchoredChassis = EdgeDrawerGeometry.chassisRect(panelOrigin: anchored, preset: preset)
        guard EdgeDrawerGeometry.isEdgeOpen(edge, on: idx, chassis: anchoredChassis, screens: screens) else {
            phase = .floating
            return (panelOrigin, false)
        }
        phase = .dockedCollapsed(edge: edge, needsArmReset: false)
        return (anchored, true)
    }

    public mutating func beginDrag(
        panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        currentCollapseProgress: Double
    ) -> EdgePoint {
        clearHoverTimers()
        clearDragOvershoot()
        let adjustedOrigin: EdgePoint
        if let edge = dockedEdge, currentCollapseProgress > 0.001 {
            let p = max(0.0, min(1.0, currentCollapseProgress))
            let offset = EdgeDrawerGeometry.visualOffsetAppKit(
                edge: edge,
                preset: preset,
                collapseProgress: p
            )
            adjustedOrigin = EdgePoint(x: panelOrigin.x + offset.x, y: panelOrigin.y + offset.y)
            let overshoot = EdgeDrawerGeometry.slideDistance(for: edge, preset: preset) * p - EdgeDrawerGeometry.openGap
            if overshoot > EdgeDrawerGeometry.maxDragOvershoot {
                dragExtraOvershootEdge = edge
                dragExtraOvershootAmount = overshoot
            }
        } else {
            adjustedOrigin = panelOrigin
        }
        phase = .dragging(previewEdge: nil, previewScreenIndex: nil)
        return adjustedOrigin
    }

    public mutating func updateDrag(
        panelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds],
        enabled: Bool
    ) -> (clampedOrigin: EdgePoint, previewEdge: DockEdge?, previewChanged: Bool) {
        let extra = dragExtraOvershootEdge.map { ($0, dragExtraOvershootAmount) }
        let clamped = EdgeDrawerGeometry.clampDragOrigin(
            panelOrigin,
            preset: preset,
            screens: screens,
            enabled: enabled,
            extraOvershoot: extra
        )
        if let extraEdge = dragExtraOvershootEdge {
            let clampedChassis = EdgeDrawerGeometry.chassisRect(panelOrigin: clamped, preset: preset)
            let baseMax = enabled ? EdgeDrawerGeometry.maxDragOvershoot : 0.0
            if let idx = EdgeDrawerGeometry.screenIndex(for: clampedChassis, in: screens) {
                let curOvershoot = -EdgeDrawerGeometry.distanceToEdge(extraEdge, chassis: clampedChassis, screen: screens[idx])
                if curOvershoot <= baseMax {
                    clearDragOvershoot()
                } else {
                    dragExtraOvershootAmount = min(dragExtraOvershootAmount, curOvershoot)
                }
            } else {
                clearDragOvershoot()
            }
        }

        let prevEdge = previewEdge
        guard enabled else {
            phase = .dragging(previewEdge: nil, previewScreenIndex: nil)
            return (clamped, nil, prevEdge != nil)
        }
        let candidate = EdgeDrawerGeometry.detectEdgeCandidate(
            panelOrigin: clamped,
            preset: preset,
            screens: screens,
            currentPreview: prevEdge
        )
        phase = .dragging(previewEdge: candidate?.edge, previewScreenIndex: candidate?.screenIndex)
        return (clamped, candidate?.edge, candidate?.edge != prevEdge)
    }

    public mutating func endDrag(
        panelOrigin: EdgePoint,
        mouseLocation: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds],
        enabled: Bool
    ) -> EdgeDragEndOutcome {
        clearHoverTimers()
        let extra = dragExtraOvershootEdge.map { ($0, dragExtraOvershootAmount) }
        let clamped = EdgeDrawerGeometry.clampDragOrigin(
            panelOrigin,
            preset: preset,
            screens: screens,
            enabled: enabled,
            extraOvershoot: extra
        )
        clearDragOvershoot()
        guard enabled,
              let candidate = EdgeDrawerGeometry.detectEdgeCandidate(
                  panelOrigin: clamped,
                  preset: preset,
                  screens: screens,
                  currentPreview: previewEdge
              ) else {
            let safeFloating = EdgeDrawerGeometry.clampDragOrigin(
                clamped,
                preset: preset,
                screens: screens,
                enabled: enabled
            )
            phase = .floating
            return .floating(origin: safeFloating)
        }
        let screen = screens[candidate.screenIndex]
        let anchored = EdgeDrawerGeometry.anchoredExpandedOrigin(
            for: candidate.edge,
            currentPanelOrigin: clamped,
            preset: preset,
            screen: screen
        )
        let zones = EdgeDrawerGeometry.triggerZones(
            edge: candidate.edge,
            expandedPanelOrigin: anchored,
            preset: preset,
            screen: screen
        )
        let mouseAlreadyAtTrigger = zones.lipZone.contains(mouseLocation) || zones.outerZone.contains(mouseLocation)
        phase = .dockedCollapsed(edge: candidate.edge, needsArmReset: mouseAlreadyAtTrigger)
        return .docked(edge: candidate.edge, expandedOrigin: anchored, screenIndex: candidate.screenIndex)
    }

    public mutating func handlePointerSample(
        mouseLocation: EdgePoint,
        expandedPanelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screen: ScreenBounds,
        canInteract: () -> Bool,
        keepOpenHeld: Bool,
        mouseButtonsPressed: Bool,
        now: Double
    ) -> EdgeDrawerAction {
        switch phase {
        case .floating, .dragging:
            clearHoverTimers()
            return .none

        case .dockedCollapsed(let edge, let needsArmReset):
            let zones = EdgeDrawerGeometry.triggerZones(
                edge: edge,
                expandedPanelOrigin: expandedPanelOrigin,
                preset: preset,
                screen: screen
            )
            let inLip = zones.lipZone.contains(mouseLocation)
            let inOuter = zones.outerZone.contains(mouseLocation)
            let inTrigger = inLip || inOuter

            if needsArmReset {
                if !inTrigger {
                    phase = .dockedCollapsed(edge: edge, needsArmReset: false)
                }
                hoverEnterAt = nil
                return .none
            }

            guard !mouseButtonsPressed, inTrigger, canInteract() else {
                hoverEnterAt = nil
                return .none
            }

            let requiredDelay = inLip
                ? EdgeDrawerGeometry.lipHoverOpenDelay
                : EdgeDrawerGeometry.outerEdgeHoverOpenDelay
            if let enterAt = hoverEnterAt {
                hoverEnterDelay = min(hoverEnterDelay, requiredDelay)
                let elapsed = now - enterAt
                if elapsed >= hoverEnterDelay {
                    clearHoverTimers()
                    phase = .dockedExpanded(edge: edge, pinnedUntil: nil)
                    return .expand
                }
                return .scheduleCheck(after: max(0.005, hoverEnterDelay - elapsed))
            } else {
                hoverEnterAt = now
                hoverEnterDelay = requiredDelay
                return .scheduleCheck(after: requiredDelay)
            }

        case .dockedExpanded(let edge, let pinnedUntil):
            let keepZone = EdgeDrawerGeometry.keepOpenZone(
                edge: edge,
                expandedPanelOrigin: expandedPanelOrigin,
                preset: preset,
                screen: screen
            )
            if keepOpenHeld || keepZone.contains(mouseLocation) {
                hoverLeaveAt = nil
                if keepZone.contains(mouseLocation), pinnedUntil != nil {
                    phase = .dockedExpanded(edge: edge, pinnedUntil: nil)
                }
                return .none
            }

            if let until = pinnedUntil {
                if now < until {
                    hoverLeaveAt = nil
                    return .scheduleCheck(after: max(0.005, until - now))
                }
                phase = .dockedExpanded(edge: edge, pinnedUntil: nil)
            }

            if let leaveAt = hoverLeaveAt {
                let elapsed = now - leaveAt
                if elapsed >= EdgeDrawerGeometry.hoverCloseDelay {
                    clearHoverTimers()
                    phase = .dockedCollapsed(edge: edge, needsArmReset: false)
                    return .collapse
                }
                return .scheduleCheck(after: max(0.005, EdgeDrawerGeometry.hoverCloseDelay - elapsed))
            } else {
                hoverLeaveAt = now
                return .scheduleCheck(after: EdgeDrawerGeometry.hoverCloseDelay)
            }
        }
    }

    @discardableResult
    public mutating func revealBriefly(duration: Double = EdgeDrawerGeometry.alarmRevealDuration, now: Double) -> Bool {
        guard case .dockedCollapsed(let edge, _) = phase else { return false }
        clearHoverTimers()
        phase = .dockedExpanded(edge: edge, pinnedUntil: now + max(0.5, duration))
        return true
    }

    @discardableResult
    public mutating func expandNow() -> Bool {
        guard case .dockedCollapsed(let edge, _) = phase else { return false }
        clearHoverTimers()
        phase = .dockedExpanded(edge: edge, pinnedUntil: nil)
        return true
    }

    public mutating func reanchor(
        currentPanelOrigin: EdgePoint,
        preset: WidgetSizePreset,
        screens: [ScreenBounds]
    ) -> (expandedOrigin: EdgePoint, keptDocked: Bool) {
        guard let edge = dockedEdge else {
            return (currentPanelOrigin, false)
        }
        let chassis = EdgeDrawerGeometry.chassisRect(panelOrigin: currentPanelOrigin, preset: preset)
        guard let idx = EdgeDrawerGeometry.screenIndex(for: chassis, in: screens) else {
            clearHoverTimers()
            clearDragOvershoot()
            phase = .floating
            return (currentPanelOrigin, false)
        }
        let anchored = EdgeDrawerGeometry.anchoredExpandedOrigin(
            for: edge,
            currentPanelOrigin: currentPanelOrigin,
            preset: preset,
            screen: screens[idx]
        )
        let anchoredChassis = EdgeDrawerGeometry.chassisRect(panelOrigin: anchored, preset: preset)
        guard EdgeDrawerGeometry.isEdgeOpen(edge, on: idx, chassis: anchoredChassis, screens: screens) else {
            clearHoverTimers()
            clearDragOvershoot()
            phase = .floating
            return (currentPanelOrigin, false)
        }
        return (anchored, true)
    }

    @discardableResult
    public mutating func undock() -> Bool {
        guard dockedEdge != nil || isDragging else { return false }
        clearHoverTimers()
        clearDragOvershoot()
        phase = .floating
        return true
    }

    private mutating func clearHoverTimers() {
        hoverEnterAt = nil
        hoverEnterDelay = 0
        hoverLeaveAt = nil
    }

    private mutating func clearDragOvershoot() {
        dragExtraOvershootEdge = nil
        dragExtraOvershootAmount = 0
    }
}
