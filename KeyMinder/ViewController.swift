//
//  ViewController.swift
//  KeyboardManager
//
//  Created by Oleksandr Tubolets on 08.07.2025.
//

import Cocoa

class ViewController: NSViewController {

    private let loginItemCheckbox = NSButton(checkboxWithTitle: "Запускать при входе", target: nil, action: nil)
    private let menuBarIconCheckbox = NSButton(checkboxWithTitle: "Показывать иконку в меню-баре", target: nil, action: nil)
    private let hintLabel = NSTextField(wrappingLabelWithString:
        "Если иконка скрыта, откройте KeyMinder заново из Applications, чтобы вернуть это окно.")

    override func viewDidLoad() {
        super.viewDidLoad()

        loginItemCheckbox.target = self
        loginItemCheckbox.action = #selector(loginItemToggled)

        menuBarIconCheckbox.target = self
        menuBarIconCheckbox.action = #selector(menuBarIconToggled)

        hintLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.preferredMaxLayoutWidth = 420

        let stack = NSStackView(views: [loginItemCheckbox, menuBarIconCheckbox, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 20)
        ])
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        view.window?.title = "KeyMinder Settings"
        refresh()
    }

    // Login item can change from System Settings while the window is closed, so re-read on every appearance
    private func refresh() {
        loginItemCheckbox.state = LoginItem.isEnabled ? .on : .off
        menuBarIconCheckbox.state = UserDefaults.standard.bool(forKey: "ShowMenuBarIcon") ? .on : .off
    }

    @objc private func loginItemToggled() {
        let enabled = loginItemCheckbox.state == .on
        do {
            try LoginItem.setEnabled(enabled)
        } catch {
            loginItemCheckbox.state = enabled ? .off : .on
            NSAlert(error: error).runModal()
        }
    }

    @objc private func menuBarIconToggled() {
        let visible = menuBarIconCheckbox.state == .on
        (NSApp.delegate as? AppDelegate)?.setMenuBarIconVisible(visible)
    }

    override var representedObject: Any? {
        didSet {
        // Update the view, if already loaded.
        }
    }

}
