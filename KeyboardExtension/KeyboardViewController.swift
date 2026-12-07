import SwiftUI
import UIKit
import AICore

final class KeyboardViewController: UIInputViewController {
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var viewModel: KeyboardViewModel?

    override func viewDidLoad() {
        super.viewDidLoad()

        let store = SharedConfigStore()
        let vm = KeyboardViewModel(
            store: store,
            readDraftText: { [weak self] in
                self?.readCurrentDraft() ?? ""
            },
            insertText: { [weak self] text in
                self?.textDocumentProxy.insertText(text)
            },
            replaceDraftText: { [weak self] newText in
                self?.replaceCurrentDraft(with: newText)
            },
            appendToDraftText: { [weak self] addition in
                self?.appendToCurrentDraft(addition)
            },
            deleteBackward: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
            },
            nextKeyboard: { [weak self] in
                self?.advanceToNextInputMode()
            },
            openHostURL: { [weak self] url in
                self?.openURLFromExtension(url)
            }
        )
        self.viewModel = vm

        let rootView = KeyboardRootView(
            vm: vm,
            needsGlobeKey: needsInputModeSwitchKey
        )
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.heightAnchor.constraint(greaterThanOrEqualToConstant: 292),
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel?.refreshContext()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        viewModel?.refreshContext()
    }

    private func readCurrentDraft() -> String {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        return (before + after).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func replaceCurrentDraft(with newText: String) {
        if let after = textDocumentProxy.documentContextAfterInput, !after.isEmpty {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: after.count)
        }
        var safety = 0
        while let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty, safety < 4000 {
            textDocumentProxy.deleteBackward()
            safety += 1
        }
        textDocumentProxy.insertText(newText)
    }

    private func appendToCurrentDraft(_ addition: String) {
        if let after = textDocumentProxy.documentContextAfterInput, !after.isEmpty {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: after.count)
        }
        let existing = textDocumentProxy.documentContextBeforeInput ?? ""
        let sep = existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        textDocumentProxy.insertText(sep + addition)
    }

    private func openURLFromExtension(_ url: URL) {
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication {
                app.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = r.next
        }
    }
}
