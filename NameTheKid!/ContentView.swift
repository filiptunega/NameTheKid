//
//  ContentView.swift
//  NameTheKid!
//
//  Created by Filip Tunega on 15/05/2026.
//

import SwiftUI
import Combine
import PhotosUI

struct Person: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var imageFilename: String // stored in documents directory
}

@MainActor
final class PeopleStore: SwiftUI.ObservableObject {
    @Published private(set) var people: [Person] = []

    private let peopleKey = "people-store.json"

    init() {
        load()
    }

    func add(image: UIImage, suggestedName: String = "") async throws {
        let id = UUID()
        let filename = "person_\(id).jpg"
        try saveImage(image, named: filename)
        let person = Person(id: id, name: suggestedName, imageFilename: filename)
        people.append(person)
        save()
    }

    func updateName(for person: Person, to newName: String) {
        guard let idx = people.firstIndex(of: person) else { return }
        people[idx].name = newName
        save()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets { deleteAssets(for: people[index]) }
        people.remove(atOffsets: offsets)
        save()
    }

    func image(for person: Person) -> UIImage? {
        let url = documentsDirectory().appendingPathComponent(person.imageFilename)
        return UIImage(contentsOfFile: url.path)
    }

    // MARK: - Persistence
    private func documentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func saveImage(_ image: UIImage, named name: String) throws {
        let url = documentsDirectory().appendingPathComponent(name)
        guard let data = image.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: [.atomic])
    }

    private func deleteAssets(for person: Person) {
        let url = documentsDirectory().appendingPathComponent(person.imageFilename)
        try? FileManager.default.removeItem(at: url)
    }

    private func save() {
        let url = documentsDirectory().appendingPathComponent(peopleKey)
        do {
            let data = try JSONEncoder().encode(people)
            try data.write(to: url, options: [.atomic])
        } catch {
            print("Failed to save people: \(error)")
        }
    }

    private func load() {
        let url = documentsDirectory().appendingPathComponent(peopleKey)
        guard let data = try? Data(contentsOf: url) else { return }
        do {
            people = try JSONDecoder().decode([Person].self, from: data)
        } catch {
            print("Failed to load people: \(error)")
            people = []
        }
    }
}

struct ContentView: View {
    @StateObject private var store = PeopleStore()

    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Knižnica", systemImage: "person.3") }
            QuizView()
                .tabItem { Label("Kvíz", systemImage: "questionmark.circle") }
        }
        .environmentObject(store)
    }
}

struct LibraryView: View {
    @EnvironmentObject private var store: PeopleStore
    @State private var photoItem: PhotosPickerItem?
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            Group {
                if store.people.isEmpty {
                    ContentUnavailableView(
                        "Žiadne osoby",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Pridajte fotky z galérie a pomenujte ich.")
                    )
                } else {
                    List {
                        ForEach(store.people) { person in
                            HStack(spacing: 12) {
                                PersonThumbnail(person: person)
                                VStack(alignment: .leading) {
                                    TextField("Meno", text: Binding(
                                        get: { person.name },
                                        set: { store.updateName(for: person, to: $0) }
                                    ))
                                    .textFieldStyle(.roundedBorder)
                                    .submitLabel(.done)
                                    .font(.headline)
                                    Text(person.imageFilename)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete(perform: store.delete)
                    }
                }
            }
            .navigationTitle("Knižnica")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                        Label("Pridať", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
            .onChange(of: photoItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        try? await store.add(image: image)
                    }
                    await MainActor.run { photoItem = nil }
                }
            }
        }
    }
}

struct PersonThumbnail: View {
    @EnvironmentObject private var store: PeopleStore
    let person: Person

    var body: some View {
        Group {
            if let uiImage = store.image(for: person) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle")
                    .resizable()
                    .scaledToFit()
                    .padding(12)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10).stroke(.quaternary)
        }
    }
}

struct QuizView: View {
    @EnvironmentObject private var store: PeopleStore
    @State private var current: Person?
    @State private var options: [Person] = []
    @State private var feedback: String?
    @State private var score: Int = 0
    @State private var round: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let current, let ui = store.image(for: current) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(radius: 3)
                } else {
                    ContentUnavailableView("Nie je čo hádať", systemImage: "photo.on.rectangle.angled", description: Text("Pridajte aspoň 2 osoby do knižnice."))
                }

                VStack(spacing: 12) {
                    ForEach(options) { person in
                        Button(action: { choose(person) }) {
                            Text(person.name.isEmpty ? "(bez mena)" : person.name)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(current == nil)
                    }
                }

                if let feedback { Text(feedback).font(.headline) }

                HStack {
                    Text("Skóre: \(score)")
                    Spacer()
                    Button("Nové kolo") { nextRound() }
                        .buttonStyle(.bordered)
                        .disabled(store.people.count < 2)
                }
            }
            .padding()
            .navigationTitle("Kvíz")
            .onAppear { prepareIfNeeded() }
        }
    }

    private func prepareIfNeeded() {
        guard current == nil else { return }
        nextRound()
    }

    private func nextRound() {
        feedback = nil
        round += 1
        let named = store.people
        guard named.count >= 2 else { current = nil; options = []; return }
        current = named.randomElement()
        var others = named.filter { $0.id != current!.id }
        others.shuffle()
        var opts = [current!]
        opts.append(contentsOf: others.prefix(3))
        opts.shuffle()
        options = opts
    }

    private func choose(_ person: Person) {
        guard let current else { return }
        if person.id == current.id {
            score += 1
            feedback = "Správne!"
        } else {
            feedback = "Zle. Správne meno je: \(current.name.isEmpty ? "(bez mena)" : current.name)"
        }
        // prepare next after short delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            nextRound()
        }
    }
}

#Preview {
    ContentView()
}

