import SwiftUI
import UniformTypeIdentifiers

/// Preview a fixed before/after boundary. The order changes once, after a successful payload read.
struct TabReorderDropDelegate: DropDelegate {
    let axis: Axis
    /// The row's length along `axis`, read when the drop moves (not captured at render time).
    let length: MeasuredLength
    @Binding var preview: Bool?
    let accepts: @MainActor (String) -> Bool
    /// The tab being dragged in this window, read only while the pointer is over the row.
    let source: @MainActor () -> String?
    let perform: @MainActor (String, Bool) -> Void
    /// The window's state, so a tab dragged from another window is brought here first.
    var into: BrowserState? = nil
    /// A group dropped before or after this row (a group placed among the tabs, or beside the group this tab is in). `accepts`
    /// says whether it goes on that side. Nil refuses groups.
    var group: (source: @MainActor () -> String?, accepts: @MainActor (Bool) -> Bool, perform: @MainActor (String, Bool) -> Void)? = nil

    /// A group drag is one only while a group is being dragged here (`draggingFolderID`): a tab drag can also report
    /// the group type, and treating it as a group refused every tab drop on loose and pinned rows.
    private var groupDragged: Bool { group?.source() != nil }

    func validateDrop(info: DropInfo) -> Bool {
        if groupDragged { return info.hasItemsConforming(to: [.ikagoGroup]) }
        return info.hasItemsConforming(to: [.ikagoTab]) && (source().map(accepts) ?? true)
    }

    func dropEntered(info: DropInfo) { updatePreview(info) }
    /// One check per move, and the line or hint written only when it changes.
    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info), groupAccepted(info) else { set(nil); return DropProposal(operation: .cancel) }
        updatePreview(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { set(nil) }

    func performDrop(info: DropInfo) -> Bool {
        defer { preview = nil }
        if groupDragged, let group, let provider = info.itemProviders(for: [.ikagoGroup]).first {
            let after = isAfter(info.location)
            guard group.accepts(after) else { return false }
            GroupDrag.load(provider) { id in group.perform(id, after) }
            return true
        }
        guard let provider = info.itemProviders(for: [.ikagoTab]).first else { return false }
        let after = isAfter(info.location)
        TabDrag.load(provider, into: into, reversed: after) { id in
            guard accepts(id) else { return }
            perform(id, after)
        }
        return true
    }

    private func updatePreview(_ info: DropInfo) {
        set(validateDrop(info: info) && groupAccepted(info) ? isAfter(info.location) : nil)
    }
    /// A group goes only on the sides the row allows; tabs go on both.
    private func groupAccepted(_ info: DropInfo) -> Bool {
        guard groupDragged, let group else { return true }
        return group.accepts(isAfter(info.location))
    }
    private func set(_ value: Bool?) { if preview != value { preview = value } }
    private func isAfter(_ location: CGPoint) -> Bool {
        length.value > 0 && (axis == .horizontal ? location.x : location.y) >= length.value / 2
    }
}

/// A row's measured length, kept outside SwiftUI's observation: it changes on every frame of strip motion and
/// window resizing, and only a drop reads it, so storing it in `@State` would re-render every row each frame.
final class MeasuredLength {
    var value: CGFloat = 0
    init(_ value: CGFloat = 0) { self.value = value }
}
