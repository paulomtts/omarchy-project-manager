import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "../../core/domain/tidy.js" as Tidy
import "../components" as UI
import "../theme" as T

// One proposal for the notes: a line with its kind, its title and its buttons, and
// opened the text now and after side by side with the proof. A question has its
// answers instead of Accept. It renders and emits only; the words of the notes and of
// the AI are always shown as plain words.
UI.SoftBox {
  id: card
  objectName: "tidyProposal" + card.index

  property int index: -1
  property int cursorIndex: -1
  property bool scrollOnCursor: false
  property var proposal: null
  property bool open: false
  property string decided: "open"   // Tidy.stateOf: open | accept | answer | skip | outOfDate
  property bool busy: false
  // A question: the option being looked at (-1 own words, -2 none), the words typed,
  // and the sentence the note would get.
  property int picked: -2
  property string ownWords: ""
  property string line: ""
  property bool answerGiven: false

  readonly property var p: card.proposal || ({ id: "", kind: "", title: "", reason: "", files: [], before: [], proof: [] })
  readonly property bool question: card.p.kind === "ask"
  readonly property color kindTint: Tidy.kindColor(card.p.kind, card.warnInk)
  // Tearing the card down nulls its theme while these bindings still run once.
  readonly property color accentInk: card.theme ? card.theme.accent : card.ink
  readonly property color warnInk: card.theme ? card.theme.warn : card.ink
  readonly property color urgentInk: card.theme ? card.theme.urgent : card.ink
  readonly property color dimInk: card.theme ? card.theme.dim : card.ink
  readonly property color fileInk: card.theme ? card.theme.levelStory : card.ink
  readonly property bool hasCursor: card.index >= 0 && card.index === card.cursorIndex

  signal toggled()
  signal hovered(int index)
  signal accepted()
  signal skipped()
  signal undone()
  signal optionPicked(int at)
  signal wordsEdited(string text)
  signal answered()
  signal revealRequested(var item)

  theme: T.Theme {}
  tint: card.hasCursor ? Qt.alpha(card.ink, 0.6) : card.open ? Qt.alpha(card.kindTint, 0.55) : Qt.alpha(card.ink, 0.12)
  fill: card.open ? Qt.alpha(card.kindTint, 0.045) : card.hasCursor ? Qt.alpha(card.ink, 0.06) : "transparent"
  spacing: Style.space(10)
  padding: Style.space(10)
  onHasCursorChanged: if (card.hasCursor && card.scrollOnCursor) card.revealRequested(head)

  Item {
    id: head
    width: parent.width
    height: headRow.implicitHeight

    MouseArea {
      objectName: "tidyHead" + card.index
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: card.hovered(card.index)
      onClicked: card.toggled()
    }

    RowLayout {
      id: headRow
      width: parent.width
      spacing: Style.space(10)

      UI.ThemedText { theme: card.theme; variant: "dim"; text: card.open ? "▾" : "▸" }
      Item {
        Layout.preferredWidth: Style.space(88)
        Layout.preferredHeight: badge.height
        UI.Badge { id: badge; theme: card.theme; text: Tidy.kindLabel(card.p.kind); tint: card.kindTint }
      }
      UI.ThemedText {
        objectName: "tidyTitle" + card.index
        theme: card.theme
        textFormat: Text.PlainText
        font.bold: card.open
        opacity: card.decided === "outOfDate" || card.decided === "skip" ? 0.55 : 1
        Layout.fillWidth: true
        elide: Text.ElideRight
        text: card.p.title
      }
      UI.ThemedText {
        objectName: "tidyFacts" + card.index
        theme: card.theme
        variant: "caption"
        textFormat: Text.PlainText
        Layout.maximumWidth: card.width * 0.4
        elide: Text.ElideRight
        text: Tidy.factsText(card.p)
      }
      UI.ThemedText {
        objectName: "tidyMark" + card.index
        theme: card.theme
        variant: "small"
        visible: text !== ""
        text: card.decided === "accept" ? "✓ Accepted" : card.decided === "answer" ? "✓ Answered"
          : card.decided === "skip" ? "Skipped" : card.decided === "outOfDate" ? "Out of date" : ""
        color: card.decided === "outOfDate" ? card.warnInk : card.decided === "skip" ? card.dimInk : card.accentInk
      }
      UI.ActionButton {
        objectName: "tidySkip" + card.index
        visible: card.decided === "open"
        enabled: !card.busy
        theme: card.theme
        text: card.question ? "Leave it open" : "Skip"
        onClicked: card.skipped()
      }
      UI.ActionButton {
        objectName: "tidyAccept" + card.index
        visible: card.decided === "open" && !card.question
        enabled: !card.busy
        theme: card.theme
        text: "Accept"
        tone: "accent"
        onClicked: card.accepted()
      }
      UI.ActionButton {
        objectName: "tidyUndo" + card.index
        visible: card.decided !== "open" && card.decided !== "outOfDate"
        enabled: !card.busy
        theme: card.theme
        text: "Undo"
        onClicked: card.undone()
      }
    }
  }

  UI.ThemedText {
    objectName: "tidyReason" + card.index
    visible: text !== ""
    theme: card.theme
    variant: "caption"
    textFormat: Text.PlainText
    width: parent.width
    wrapMode: Text.WordWrap
    text: card.decided === "outOfDate" ? "A note of this proposal changed after the AI read it, so it will not be written."
      + (card.line !== "" && card.answerGiven ? " Your answer is kept: open this to see it." : "") : card.p.reason
  }

  Loader {
    active: card.open && card.proposal !== null
    visible: active
    width: parent.width
    sourceComponent: Column {
      spacing: Style.space(10)

      Row {
        id: sides
        width: parent.width
        spacing: Style.space(12)
        readonly property real side: (width - spacing) / 2
        readonly property real tall: Math.max(before.implicitHeight, after.implicitHeight)

        Side {
          id: before
          objectName: "tidyBefore" + card.index
          width: sides.side; height: sides.tall
          heading: card.question ? "The notes say" : "Now"
          headingColor: card.dimInk
          notes: card.p.before
          markColor: card.urgentInk
        }
        Side {
          id: after
          objectName: "tidyAfter" + card.index
          width: sides.side; height: sides.tall
          tint: Qt.alpha(card.accentInk, 0.5)
          heading: !card.question ? "After" : card.decided === "outOfDate" ? "Your answer, not written" : "What the note will say, after your answer"
          headingColor: card.accentInk
          notes: card.question ? Tidy.answerPreview(card.p, card.picked, card.line) : card.p.after
          markColor: card.accentInk
          nothing: card.question ? "Choose an answer below." : "The note goes. It stays in the backup."
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(4)
        Repeater {
          model: [["Left out", card.p.left_out || ""], ["Proof", (card.p.proof || []).join("\n")], ["Links", Tidy.linksText(card.p)]]
            .filter(function(row) { return row[1] !== "" })
          Row {
            id: why
            required property var modelData
            width: parent.width
            spacing: Style.space(10)
            UI.ThemedText { width: Style.space(64); theme: card.theme; variant: "caption"; font.bold: true; text: why.modelData[0] }
            UI.ThemedText {
              objectName: "tidy" + why.modelData[0].replace(" ", "") + card.index
              width: parent.width - Style.space(74)
              theme: card.theme
              variant: "caption"
              color: Qt.darker(card.ink, 1.2)
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: why.modelData[1]
            }
          }
        }
      }

      Flow {
        visible: card.question && card.decided === "open"
        width: parent.width
        spacing: Style.space(8)
        Repeater {
          model: card.question ? card.p.options.map(function(o) { return o.label }).concat(["Something else…"]) : []
          UI.ActionButton {
            id: option
            required property string modelData
            required property int index
            readonly property int at: option.index < card.p.options.length ? option.index : -1
            objectName: "tidyOption" + card.index + "_" + option.at
            theme: card.theme
            enabled: !card.busy
            tone: card.picked === option.at ? "warn" : "normal"
            text: (card.picked === option.at ? "● " : "○ ") + option.modelData
              + (option.at >= 0 && option.at === card.p.suggested ? " (suggested)" : "")
            onClicked: card.optionPicked(option.at)
          }
        }
        TextField {
          objectName: "tidyWords" + card.index
          visible: card.picked === -1
          width: Style.space(320)
          foreground: card.ink
          placeholderText: "Your answer, in your words"
          maximumLength: 1000
          Component.onCompleted: text = card.ownWords
          onTextChanged: if (text !== card.ownWords) card.wordsEdited(text)
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) { focus = false; event.accepted = true }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { card.answered(); event.accepted = true }
          }
        }
        UI.ActionButton {
          objectName: "tidyAnswer" + card.index
          theme: card.theme
          enabled: !card.busy && card.line !== ""
          text: "Use this answer"
          tone: "accent"
          onClicked: card.answered()
        }
      }
    }
  }

  component Side: UI.SoftBox {
    id: side
    property string heading: ""
    property color headingColor: card.ink
    property var notes: []
    property color markColor: card.ink
    property string nothing: ""
    theme: card.theme
    spacing: Style.space(8)

    UI.ThemedText { theme: card.theme; variant: "caption"; font.bold: true; color: side.headingColor; text: side.heading }
    UI.ThemedText {
      visible: side.notes.length === 0 && side.nothing !== ""
      theme: card.theme
      variant: "small"
      color: card.dimInk
      width: parent.width
      wrapMode: Text.WordWrap
      text: side.nothing
    }
    Repeater {
      model: side.notes
      Column {
        id: one
        required property var modelData
        width: parent.width
        spacing: Style.space(2)
        UI.ThemedText { theme: card.theme; variant: "caption"; color: card.fileInk; textFormat: Text.PlainText; text: one.modelData.file }
        UI.ThemedText {
          theme: card.theme
          variant: "small"
          width: parent.width
          wrapMode: Text.Wrap
          textFormat: Text.StyledText
          text: Tidy.marked(one.modelData.text, one.modelData.marks, String(side.markColor))
        }
      }
    }
  }
}
