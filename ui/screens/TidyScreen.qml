import QtQuick
import QtQuick.Layouts
import qs.Commons
import "../../core/domain/tidy.js" as Tidy
import "../components" as UI
import "../theme" as T

// The Tidy up page, fed from the tidy store: the proposals to decide on, and after
// the writing what was written, whether the notes are in order, and the way back.
Column {
  id: screen
  objectName: "tidyScreen"
  spacing: Style.space(10)

  property var app
  property var navigator
  property var theme: T.Theme {}
  readonly property var tidy: screen.app.tidy
  readonly property var report: screen.tidy.list && screen.tidy.list.report ? screen.tidy.list.report : null

  signal revealRequested(var item)

  visible: screen.app.nav.viewMode === "tidy" && !!screen.app.projects.selectedProject

  UI.ThemedText {
    objectName: "tidyLost"
    readonly property var lost: screen.tidy.list && screen.tidy.list.lost ? screen.tidy.list.lost : null
    visible: lost !== null
    theme: screen.theme
    variant: "caption"
    color: screen.theme.urgent
    textFormat: Text.PlainText
    width: parent.width
    wrapMode: Text.Wrap
    text: lost === null ? "" : "A writing was cut off, and these notes could not be put back, for their copies are gone: "
      + lost.files.join(", ") + ". The copies were in " + lost.backup
  }

  Column {
    visible: screen.tidy.stage === "list"
    width: parent.width
    spacing: Style.space(10)

    RowLayout {
      width: parent.width
      spacing: Style.space(12)
      Column {
        Layout.fillWidth: true
        spacing: Style.space(3)
        UI.ThemedText {
          objectName: "tidyHeading"
          theme: screen.theme
          variant: "heading"
          text: screen.tidy.all.length === 0 ? "Nothing to tidy"
            : Tidy.plural(screen.tidy.all.length, "proposal") + (screen.tidy.list && screen.tidy.list.ifAll ? " for " + Tidy.plural(screen.tidy.list.ifAll.notes, "note") : "")
        }
        UI.ThemedText {
          objectName: "tidyIfAll"
          theme: screen.theme
          variant: "caption"
          width: parent.width
          wrapMode: Text.WordWrap
          text: screen.tidy.all.length === 0 ? (screen.tidy.list ? screen.tidy.list.label : "") + " read every note and found nothing to change."
            : Tidy.ifAllText(screen.tidy.list ? screen.tidy.list.ifAll : null)
        }
        UI.ThemedText {
          objectName: "tidyUnusable"
          readonly property int count: screen.tidy.list ? Number(screen.tidy.list.unusable) || 0 : 0
          visible: count > 0
          theme: screen.theme
          variant: "caption"
          width: parent.width
          wrapMode: Text.WordWrap
          text: Tidy.plural(count, "more proposal") + (count === 1 ? " was" : " were") + " left out: it did not fit the notes, or gave no proof."
        }
      }
      UI.ActionButton {
        objectName: "tidyAcceptAll"
        visible: screen.tidy.tally.open > 0
        enabled: !screen.tidy.busy
        theme: screen.theme
        tone: "accent"
        text: (screen.tidy.tally.yes + screen.tidy.tally.skip > 0 ? "Accept the other " : "Accept all ") + screen.tidy.tally.open
        onClicked: screen.tidy.acceptAll()
      }
    }

    UI.ChipRow {
      visible: screen.tidy.all.length > 0
      width: parent.width
      theme: screen.theme
      chipPrefix: "tidyChip"
      active: screen.tidy.kind
      model: [{ id: "", label: "All", count: screen.tidy.all.length, tint: screen.theme.foreground }]
        .concat(Tidy.kindCounts(screen.tidy.all).map(function(k) {
          return { id: k.id, label: k.label, count: k.count, tint: Tidy.kindColor(k.id, screen.theme.warn) }
        }))
      onChosen: function(id) { screen.tidy.toggleKind(id) }
    }

    Repeater {
      model: screen.tidy.proposals
      UI.TidyProposal {
        id: card
        required property var modelData
        required index
        width: screen.width
        theme: screen.theme
        proposal: card.modelData
        cursorIndex: screen.app.nav.cursorIndex
        scrollOnCursor: screen.app.nav.scrollOnCursor
        open: !!screen.tidy.opened[card.modelData.id]
        decided: Tidy.stateOf(card.modelData, screen.tidy.decisions)
        busy: screen.tidy.busy
        // Read here, not inside the store's functions, so a change is seen.
        picked: { var _ = [screen.tidy.picked, screen.tidy.decisions]; return card.question ? screen.tidy.pickedOf(card.modelData) : -2 }
        ownWords: String(screen.tidy.ownWords[card.modelData.id] || "")
        line: { var _ = [card.picked, card.ownWords, screen.tidy.decisions]; return card.question ? screen.tidy.answerLine(card.modelData) : "" }
        answerGiven: { var _ = screen.tidy.decisions; return screen.tidy.given(card.modelData) !== null }
        onToggled: screen.tidy.toggle(card.modelData.id)
        onHovered: function(index) { screen.navigator.hoverCursor(index) }
        onAccepted: screen.tidy.accept(card.modelData.id)
        onSkipped: screen.tidy.skip(card.modelData.id)
        onUndone: screen.tidy.undecide(card.modelData.id)
        onOptionPicked: function(at) { screen.tidy.pick(card.modelData.id, at) }
        onWordsEdited: function(text) { screen.tidy.setOwnWords(card.modelData.id, text) }
        onAnswered: screen.tidy.answer(card.modelData.id)
        onRevealRequested: function(item) { screen.revealRequested(item) }
      }
    }
  }

  Loader {
    active: screen.tidy.stage === "end" && screen.report !== null
    visible: active
    width: parent.width
    sourceComponent: Column {
      id: end
      readonly property var checks: Tidy.checks(screen.report)
      spacing: Style.space(14)

      Column {
        width: parent.width
        spacing: Style.space(3)
        UI.ThemedText {
          objectName: "tidyEndTitle"
          readonly property bool good: Tidy.endTitle(screen.report) === "Your notes are tidy"
          theme: screen.theme
          variant: "heading"
          color: good ? screen.theme.accent : screen.theme.warn
          text: (good ? "✓ " : "") + Tidy.endTitle(screen.report)
        }
        UI.ThemedText {
          objectName: "tidyEndText"
          theme: screen.theme
          variant: "caption"
          width: parent.width
          wrapMode: Text.WordWrap
          text: screen.report.written + " of " + Tidy.plural(screen.report.total, "proposal") + " written. The reading took "
            + Tidy.timeText(screen.tidy.list.numbers.seconds) + " and " + Tidy.grouped(screen.tidy.list.numbers.tokens) + " tokens."
        }
      }

      Row {
        id: numbers
        width: parent.width
        spacing: Style.space(12)
        Repeater {
          model: [
            [screen.report.notesBefore + " → " + screen.report.notesAfter, "notes"],
            [Tidy.sizeText(screen.report.bytesBefore) + " → " + Tidy.sizeText(screen.report.bytesAfter), "all notes together"],
            [Tidy.sizeText(screen.report.indexBefore) + " → " + Tidy.sizeText(screen.report.indexAfter), "the index, read in every session"]
          ]
          UI.SoftBox {
            id: number
            required property var modelData
            width: (numbers.width - numbers.spacing * 2) / 3
            theme: screen.theme
            UI.ThemedText { theme: screen.theme; variant: "heading"; text: number.modelData[0] }
            UI.ThemedText { theme: screen.theme; variant: "caption"; text: number.modelData[1]; width: parent.width; wrapMode: Text.WordWrap }
          }
        }
      }

      UI.SoftBox {
        width: parent.width
        theme: screen.theme
        spacing: Style.space(8)
        UI.ThemedText { theme: screen.theme; font.bold: true; text: "Checked after writing" }
        Repeater {
          model: end.checks
          Row {
            id: checkRow
            required property var modelData
            required property int index
            width: parent.width
            spacing: Style.space(8)
            UI.ThemedText { theme: screen.theme; variant: "small"; text: checkRow.modelData.ok ? "✓" : "!"; color: checkRow.modelData.ok ? screen.theme.accent : screen.theme.warn }
            UI.ThemedText {
              objectName: "tidyCheck" + checkRow.index
              theme: screen.theme
              variant: "small"
              textFormat: Text.PlainText
              width: parent.width - Style.space(24)
              wrapMode: Text.WordWrap
              text: checkRow.modelData.text
            }
          }
        }
      }

      UI.SoftBox {
        visible: screen.report.left.length > 0
        width: parent.width
        theme: screen.theme
        spacing: Style.space(8)
        RowLayout {
          width: parent.width
          UI.ThemedText { theme: screen.theme; font.bold: true; text: "Not written"; Layout.fillWidth: true }
          UI.ActionButton {
            objectName: "tidyGoOn"
            visible: screen.tidy.all.length > 0
            theme: screen.theme
            text: "Decide on the rest (" + screen.tidy.all.length + ")"
            onClicked: screen.tidy.goOn = true
          }
        }
        Repeater {
          model: screen.report.left
          RowLayout {
            id: leftRow
            required property var modelData
            width: parent.width
            spacing: Style.space(12)
            Item {
              Layout.preferredWidth: Style.space(88)
              Layout.preferredHeight: leftBadge.height
              UI.Badge { id: leftBadge; theme: screen.theme; text: Tidy.kindLabel(leftRow.modelData.kind); tint: Tidy.kindColor(leftRow.modelData.kind, screen.theme.warn) }
            }
            UI.ThemedText { theme: screen.theme; variant: "small"; textFormat: Text.PlainText; text: leftRow.modelData.title; elide: Text.ElideRight; Layout.maximumWidth: screen.width * 0.5 }
            UI.ThemedText { theme: screen.theme; variant: "caption"; text: Tidy.whyText(leftRow.modelData); textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap }
          }
        }
      }

      UI.SoftBox {
        width: parent.width
        theme: screen.theme
        RowLayout {
          width: parent.width
          spacing: Style.space(12)
          Column {
            Layout.fillWidth: true
            spacing: Style.space(3)
            UI.ThemedText { theme: screen.theme; font.bold: true; text: "The old notes are kept" }
            UI.ThemedText {
              objectName: "tidyBackup"
              theme: screen.theme
              variant: "caption"
              textFormat: Text.PlainText
              width: parent.width
              wrapMode: Text.WrapAnywhere
              text: String(screen.report.backup).replace(/^\/home\/[^\/]+/, "~")
            }
            UI.ThemedText {
              objectName: "tidyEndError"
              visible: text !== ""
              theme: screen.theme
              variant: "caption"
              color: screen.theme.urgent
              textFormat: Text.PlainText
              width: parent.width
              wrapMode: Text.WordWrap
              text: screen.tidy.error
            }
          }
          UI.ActionButton {
            objectName: "tidyRestore"
            theme: screen.theme
            enabled: !screen.tidy.busy
            text: "Put the old notes back"
            tone: "danger"
            onClicked: screen.tidy.restore()
          }
          UI.ActionButton {
            objectName: "tidyDone"
            theme: screen.theme
            enabled: !screen.tidy.busy
            text: "Done"
            tone: "accent"
            onClicked: screen.tidy.done()
          }
        }
      }
    }
  }
}
