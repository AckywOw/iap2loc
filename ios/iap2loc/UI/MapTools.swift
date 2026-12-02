import SwiftUI
import UIKit

extension View {
    func buttonHint(_ text: String, show: @escaping (String) -> Void) -> some View {
        self.accessibilityHint(text)
            .highPriorityGesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in show(text) })
    }
}

/// UIKit keeps this popover anchored to its source button even on compact iPhones/iOS 16.
struct MapStylePopover: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let selection: ConsoleMapStyle
    var onSelect: (ConsoleMapStyle) -> Void
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.parent = self
        if !isPresented {
            if let popover = context.coordinator.presentedPopover, !popover.isBeingDismissed {
                popover.dismiss(animated: true)
            }
            return
        }
        guard context.coordinator.presentedPopover == nil, controller.view.window != nil else { return }
        let coordinator = context.coordinator
        let content = MapStyleOptions(selection: selection) { style in
            coordinator.parent.onSelect(style)
            coordinator.parent.isPresented = false
        }
        let host = UIHostingController(rootView: content)
        coordinator.presentedPopover = host
        host.overrideUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        host.preferredContentSize = CGSize(width: 220, height: 168)
        host.view.backgroundColor = .clear
        host.view.isOpaque = false
        host.modalPresentationStyle = .popover
        if let popover = host.popoverPresentationController {
            popover.backgroundColor = .clear
            popover.sourceView = controller.view
            popover.sourceRect = controller.view.bounds
            popover.permittedArrowDirections = .any
            popover.delegate = coordinator
        }
        controller.present(host, animated: true)
    }
    final class Coordinator: NSObject, UIPopoverPresentationControllerDelegate {
        var parent: MapStylePopover
        weak var presentedPopover: UIViewController?
        init(_ parent: MapStylePopover) { self.parent = parent }
        func adaptivePresentationStyle(for controller: UIPresentationController) -> UIModalPresentationStyle { .none }
        func adaptivePresentationStyle(for controller: UIPresentationController,
                                       traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            presentedPopover = nil
            parent.isPresented = false
        }
        func popoverPresentationControllerDidDismissPopover(_ popoverPresentationController: UIPopoverPresentationController) {
            presentedPopover = nil
            parent.isPresented = false
        }
    }
}

private struct MapStyleOptions: View {
    let selection: ConsoleMapStyle
    var onSelect: (ConsoleMapStyle) -> Void
    var body: some View {
        VStack(spacing: 0) {
            ForEach(ConsoleMapStyle.allCases) { style in
                Button { onSelect(style) } label: {
                    HStack {
                        Text(style.title)
                        Spacer()
                        if selection == style { Image(systemName: "checkmark").foregroundStyle(AppTheme.accent) }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.text)
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("mapStyle.option.\(style.rawValue)")
            }
        }
        .padding(.vertical, 9)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityIdentifier("console.mapStyle.options")
    }
}
