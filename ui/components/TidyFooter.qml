import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Cm
import "../../core/domain/tidy.js" as Tidy
import "../components" as UI
import "../theme" as T

// The bar under the proposals: what is decided, and the only button that writes.
UI.SoftBox {
  id: footer
  objectName: "tidyFooter"

  property var tally: ({ yes: 0, open: 0, ask: 0, skip: 0, outOfDate: 0 })
  property bool busy: false
  property bool reallyForget: false
  property string error: ""
  property bool afterWriting: false   // some are written already: there is an end page to go to

  signal writeRequested()
  signal forgetRequested()
  signal backRequested()

  theme: T.Theme {}
  height: footer.implicitHeight
  fill: Cm.Color.popups.background
  tint: Cm.Color.popups.border

  RowLayout {
    width: parent.width
    spacing: Style.space(12)

    UI.ThemedText {
      objectName: "tidyYes"
      theme: footer.theme
      font.bold: true
      text: footer.tally.yes + " accepted"
    }
    UI.ThemedText {
      objectName: "tidyTally"
      theme: footer.theme
      variant: "caption"
      Layout.fillWidth: true
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      color: footer.error !== "" ? footer.theme.urgent : footer.theme.dim
      text: footer.error !== "" ? footer.error
        : [Tidy.tallyText(footer.tally), "The old notes are kept before anything is written."]
          .filter(function(part) { return part !== "" }).join(". ")
    }
    UI.ActionButton {
      objectName: "tidyBack"
      visible: footer.afterWriting
      theme: footer.theme
      text: "See what was written"
      onClicked: footer.backRequested()
    }
    UI.ActionButton {
      objectName: "tidyForget"
      theme: footer.theme
      enabled: !footer.busy
      text: footer.reallyForget ? "Yes, throw it away" : footer.afterWriting ? "Throw the rest away" : "Throw the list away"
      tone: footer.reallyForget ? "danger" : "normal"
      onClicked: footer.forgetRequested()
    }
    UI.ActionButton {
      objectName: "tidyWrite"
      theme: footer.theme
      enabled: !footer.busy && footer.tally.yes > 0
      text: footer.busy ? "Writing…" : footer.tally.yes > 0 ? "Write the " + footer.tally.yes + " accepted" : "Write the accepted"
      tone: "accent"
      onClicked: footer.writeRequested()
    }
  }
}
