import SwiftUI
import AICore

struct QwertyKeyboardView: View {
    @ObservedObject var vm: KeyboardViewModel

    @State private var isShifted = true
    @State private var isNumbers = false

    private let lettersRow1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let lettersRow2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let lettersRow3 = ["z", "x", "c", "v", "b", "n", "m"]

    private let numbersRow1 = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let numbersRow2 = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
    private let numbersRow3 = [".", ",", "?", "!", "'", "#"]

    var body: some View {
        VStack(spacing: 6) {
            // Contextual 1-line ✦ AI hint strip docked right above the keys!
            if vm.isEditingCustomPrompt {
                HStack(spacing: 6) {
                    Text("✦ Prompt:")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                    Text(vm.customPrompt.isEmpty ? "Type instruction…" : vm.customPrompt)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button("Run") {
                        vm.isEditingCustomPrompt = false
                        vm.layoutMode = .aiDeck
                        vm.runCustomPrompt()
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if !vm.currentDraft.isEmpty {
                            hintPill("Fact-check draft") {
                                vm.runOnDraft(preset: .checkDraft, mode: .review)
                            }
                            hintPill("Answer my question") {
                                vm.runOnDraft(preset: .answerDraft, mode: .insert)
                            }
                            hintPill("Polish") {
                                vm.runOnDraft(preset: .polishDraft, mode: .polish)
                            }
                        } else {
                            hintPill("Answer clipboard") {
                                vm.runOnClipboard(preset: .answer, mode: .insert)
                            }
                            hintPill("Fact-check clipboard") {
                                vm.runOnClipboard(preset: .factCheck, mode: .review)
                            }
                            hintPill("Witty") {
                                vm.runOnClipboard(preset: .witty, mode: .insert)
                            }
                        }
                        hintPill("Custom…") {
                            vm.isEditingCustomPrompt = true
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }

            // Row 1
            HStack(spacing: 5) {
                ForEach(isNumbers ? numbersRow1 : lettersRow1, id: \.self) { key in
                    keyButton(displayKey(key))
                }
            }
            .padding(.horizontal, 4)

            // Row 2
            HStack(spacing: 5) {
                ForEach(isNumbers ? numbersRow2 : lettersRow2, id: \.self) { key in
                    keyButton(displayKey(key))
                }
            }
            .padding(.horizontal, isNumbers ? 4 : 18)

            // Row 3 (Shift + Keys + Backspace)
            HStack(spacing: 5) {
                Button {
                    if !isNumbers {
                        isShifted.toggle()
                    }
                } label: {
                    Image(systemName: isShifted ? "shift.fill" : "shift")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 40, height: 40)
                        .background(Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                ForEach(isNumbers ? numbersRow3 : lettersRow3, id: \.self) { key in
                    keyButton(displayKey(key))
                }

                Button(action: vm.handleBackspace) {
                    Image(systemName: "delete.left")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 40, height: 40)
                        .background(Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            // Row 4 (123 + Space + Return)
            HStack(spacing: 6) {
                Button {
                    isNumbers.toggle()
                } label: {
                    Text(isNumbers ? "ABC" : "123")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 56, height: 40)
                        .background(Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button {
                    vm.typeKey(" ")
                } label: {
                    Text("space")
                        .font(.footnote)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button(action: vm.handleReturn) {
                    Text(vm.isEditingCustomPrompt ? "Ask" : "return")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(vm.isEditingCustomPrompt ? .white : .primary)
                        .frame(width: 72, height: 40)
                        .background(
                            vm.isEditingCustomPrompt ? Color.accentColor : Color(uiColor: .systemGray4),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
        }
    }

    private func displayKey(_ raw: String) -> String {
        (!isNumbers && isShifted) ? raw.uppercased() : raw
    }

    private func keyButton(_ label: String) -> some View {
        Button {
            vm.typeKey(label)
            if !isNumbers && isShifted {
                isShifted = false
            }
        } label: {
            Text(label)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func hintPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("✦ \(title)")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color(uiColor: .systemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
