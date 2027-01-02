import QtQuick
import qs.Commons
import "../../core/domain/tidy.js" as Tidy
import "../components" as UI
import "../theme" as T

// What a tidy-up is going to do, before it does it: who reads, what it may read,
// and what it cost the last time. Before the first time nobody knows that, and
// the dialog says so. Enter starts, Escape and the backdrop cancel.
Item {
  id: dialog
  objectName: "tidyStartDialog"
  z: 100

  property bool shown: false
  property string projectName: ""
  property var info: null        // Tidy.parseDescribe's answer; null while it is on its way
  property string refusal: ""    // why it cannot start, or ""
  property bool canStart: false
  property var theme: T.Theme {}
  readonly property Item focusItem: keyItem

  signal startRequested()
  signal cancelRequested()

  visible: shown

  Item {
    id: keyItem
    objectName: "tidyStartKeys"
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) { dialog.cancelRequested(); event.accepted = true }
      else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        if (dialog.canStart) dialog.startRequested()
        event.accepted = true
      }
    }
  }

  UI.ModalCard {
    anchors.fill: parent
    shown: true
    maxWidth: Style.space(560)
    backdropObjectName: "tidyStartBackdrop"
    cardObjectName: "tidyStartCard"
    onDismissed: dialog.cancelRequested()

    UI.ThemedText {
      theme: dialog.theme
      variant: "heading"
      font.bold: true
      width: parent.width
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: "Tidy up the notes of " + dialog.projectName
    }
    UI.ThemedText {
      theme: dialog.theme
      variant: "small"
      width: parent.width
      wrapMode: Text.WordWrap
      text: "An AI reads the notes and gives you a list of proposals: notes to merge, remove, correct or shorten, "
        + "and questions only you can answer. It changes nothing. You say yes or no to each one."
    }
    Item { width: 1; height: Style.space(4) }

    UI.ThemedText {
      objectName: "tidyStartChecking"
      visible: dialog.info === null
      theme: dialog.theme
      variant: "caption"
      text: "Looking at the notes…"
    }
    Column {
      visible: dialog.info !== null
      width: parent.width
      spacing: Style.space(6)
      Repeater {
        model: dialog.info === null ? [] : [
          ["Done by", dialog.info.label],
          ["It may read", "the notes, the files of the project and its board. It can write nothing."],
          ["Time", Tidy.costText(dialog.info.last, "time")],
          ["Tokens", Tidy.costText(dialog.info.last, "tokens")]
        ]
        Row {
          id: fact
          required property var modelData
          required property int index
          width: parent.width
          spacing: Style.space(12)
          UI.ThemedText { width: Style.space(90); theme: dialog.theme; variant: "small"; color: dialog.theme.dim; text: fact.modelData[0] }
          UI.ThemedText {
            objectName: "tidyFact" + fact.index
            width: parent.width - Style.space(102)
            theme: dialog.theme
            variant: "small"
            wrapMode: Text.WordWrap
            text: fact.modelData[1]
          }
        }
      }
      UI.ThemedText {
        objectName: "tidyStartNote"
        width: parent.width
        theme: dialog.theme
        variant: "caption"
        wrapMode: Text.WordWrap
        text: dialog.info === null ? "" : Tidy.costNote(dialog.info)
      }
      UI.ThemedText {
        objectName: "tidyStartRefusal"
        visible: dialog.refusal !== ""
        width: parent.width
        theme: dialog.theme
        variant: "caption"
        color: dialog.theme.urgent
        wrapMode: Text.WordWrap
        text: dialog.refusal
      }
    }
    Item { width: 1; height: Style.space(4) }

    Row {
      anchors.right: parent.right
      spacing: Style.space(8)
      UI.ActionButton { objectName: "tidyStartCancel"; theme: dialog.theme; text: "Cancel"; onClicked: dialog.cancelRequested() }
      UI.ActionButton {
        objectName: "tidyStartGo"
        theme: dialog.theme
        text: "Start"
        tone: "accent"
        enabled: dialog.canStart
        onClicked: dialog.startRequested()
      }
    }
  }
}
