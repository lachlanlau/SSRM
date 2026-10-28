// ReferenceEditor.swift

import SwiftUI

struct ReferenceEditor: View {
    @Binding var reference: ReferenceRecord

    let yearLabel: String

    var body: some View {
        Form {
            Section {
                TitledRow(
                    title: "Reference Type",
                ) {
                    Picker("", selection: $reference.typeID) {
                        ForEach(ReferenceType.all) { type in
                            Text(type.name).tag(type.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            Section("Authors") {
                // hidden for formats that have no corporate author form
                if referenceType.allowsOrganisationAuthor {
                    Toggle("Organisation name", isOn: organisationModeBinding)
                }

                if usesOrganisationName {
                    TitledRow(title: "Organisation's Name") {
                        TextField("", text: $reference.names.organisationFullName)
                    }

                    Toggle("Abbreviate", isOn: $reference.names.isAbbreviated)

                    if reference.names.isAbbreviated {
                        TitledRow(title: "Abbreviation") {
                            TextField(
                                "",
                                text: $reference.names.organisationShortName,
                                prompt: Text(reference.names.autoAbbreviation)
                            )
                        }
                    }
                } else {
                    TitledRow(
                        title: "Author Names",
                        caption: "Enter authors, use new line for multiple Authors."
                    ) {
                        MultilineTextField(text: $reference.names.personText)
                            .frame(minHeight: 72)
                    }
                }
            }
            Section("Details") {
                ForEach(referenceType.fields) { field in
                    GenericFieldEditor(
                        field: field,
                        value: fieldBinding(for: field.key)
                    )
                }
            }

            Section("Citation Preview") {
                // images have no defined in-text form, so none is offered rather
                // than generating one that would be wrong
                if referenceType.providesInTextCitation {
                    TitledRow(title: "In-Text Citation") {
                        Text(CitationFormatter.inTextCitation(
                            for: reference,
                            yearLabel: yearLabel
                        ))
                        .textSelection(.enabled)
                    }
                }

                TitledRow(title: "Reference list entry") {
                    Text(CitationFormatter.attributed(
                        CitationFormatter.segments(for: reference, yearLabel: yearLabel)
                    ))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    if referenceType.providesInTextCitation {
                        Button("Copy In-Text Citation") {
                            Clipboard.copy(
                                CitationFormatter.inTextCitation(
                                    for: reference,
                                    yearLabel: yearLabel
                                )
                            )
                        }
                    }

                    Button("Copy Reference") {
                        Clipboard.copy(
                            citationGroups: [
                                CitationFormatter.segments(for: reference, yearLabel: yearLabel)
                            ]
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        // the form paints an opaque background of its own, which would hide the
        // sidebar material behind the column
        .scrollContentBackground(.hidden)
        // hiding the toggle leaves the stored flag untouched, and the citation
        // formatter reads that flag, so the mode is reset rather than just concealed
        .onChange(of: reference.typeID, initial: true) { _, _ in
            normaliseNameMode()
        }
    }

    private var referenceType: ReferenceType {
        ReferenceType.type(id: reference.typeID)
    }
    
    // organisation fields only render when the format allows them and the record is
    // actually in organisation mode
    private var usesOrganisationName: Bool {
        referenceType.allowsOrganisationAuthor && reference.names.isOrganisation
    }

    // non-destructive: switchToPeople keeps the organisation name, so switching back
    // to a format that allows it restores the entry
    private func normaliseNameMode() {
        guard !referenceType.allowsOrganisationAuthor, reference.names.isOrganisation else {
            return
        }

        reference.names.switchToPeople()
    }

    private func fieldBinding(for key: String) -> Binding<String> {
        Binding(
            get: { reference.values[key, default: ""] },
            set: { reference.values[key] = $0 }
        )
    }

    // toggling converts between representations without clearing either one
    private var organisationModeBinding: Binding<Bool> {
        Binding(
            get: { reference.names.isOrganisation },
            set: { useOrganisation in
                if useOrganisation {
                    reference.names.switchToOrganisation()
                } else {
                    reference.names.switchToPeople()
                }
            }
        )
    }
}

struct GenericFieldEditor: View {
    let field: FieldDefinition
    @Binding var value: String

    var body: some View {
        TitledRow(title: field.label) {
            switch field.kind {
            case .singleLine:
                TextField("", text: $value, prompt: promptText)

            case .multiLine:
                MultilineTextField(text: $value, prompt: field.placeholder)
                    .frame(minHeight: 60)

            case .date:
                DatePicker("", selection: dateBinding, displayedComponents: .date)

            case .url:
                TextField("", text: $value, prompt: promptText)
                    .textContentType(.URL)
            }
        }
    }

    private var promptText: Text? {
        guard let placeholder = field.placeholder, !placeholder.isEmpty else { return nil }
        return Text(placeholder)
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                ReferenceDateFormatter.storage.date(from: value) ?? Date()
            },
            set: {
                value = ReferenceDateFormatter.storage.string(from: $0)
            }
        )
    }
}

// text entry that accepts Return as a newline instead of submitting
struct MultilineTextField: View {
    @Binding var text: String
    var prompt: String?

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                // grey placeholder, hidden as soon as anything is typed
                if let prompt, text.isEmpty {
                    Text(prompt)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }
    }
}

// field title sits above its control, matching the standard inspector layout
struct TitledRow<Content: View>: View {
    let title: String
    var caption: String?

    @ViewBuilder var content: Content

    init(
        title: String,
        caption: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(title):")

            content
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}
