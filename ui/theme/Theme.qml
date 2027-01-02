import QtQuick
import qs.Commons
import qs.Commons as Cm
import "../../core/domain/states.js" as States

// The colours and font sizes every view and component draws with. Not a
// singleton: Panel.qml creates one bound to the bar's palette and passes it
// down, and every component keeps a default one so it renders standalone.
QtObject {
  id: theme

  property color foreground: Cm.Color.foreground
  property color dim: Qt.darker(theme.foreground, 1.55)
  property color urgent: Cm.Color.urgent
  property string fontFamily: Style.font.family

  property real bodySize: Style.font.body
  // The slightly smaller body size the markdown bodies and link rows use.
  property real smallSize: Style.font.bodySmall
  property real captionSize: Style.font.caption
  property real headingSize: Style.font.heading

  // Dark means a dark background, read off a light foreground (luminance above
  // one half). The hexes come from the Runs row design, dark value first.
  property bool dark: 0.2126 * theme.foreground.r + 0.7152 * theme.foreground.g
    + 0.0722 * theme.foreground.b > 0.5
  property color levelMilestone: theme.dark ? "#aab8ff" : "#2b3f9e"
  property color levelStory: theme.dark ? "#8196ee" : "#4a67d6"
  property color levelSubtask: theme.dark ? "#5d70b8" : "#7f93d9"
  property color closeTone: theme.dark ? "#ff9442" : "#c4560a"
  property color warn: theme.dark ? "#f2b84b" : "#a86b00"
  property color accent: theme.dark ? "#7fb069" : "#2f7d32"
  // What a run does to its cards, wherever that is said in colour: the Graph's
  // nodes, the Board, the Runs list, the run page and the counters. The values
  // are states.js's, which every reader asks (States.color).
  property color running: States.runColor("running", theme.dark)
  property color paused: States.runColor("paused", theme.dark)

  // The four parts of a card's time on Run detail. Chosen to stay apart for
  // colour-blind readers in this order; the bars keep a gap and a key as well.
  property color stepPlan: theme.dark ? "#3987e5" : "#2a78d6"
  property color stepBuild: theme.dark ? "#d95926" : "#eb6834"
  property color stepReview: theme.dark ? "#199e70" : "#1baf7a"
  property color stepTest: theme.dark ? "#c98500" : "#eda100"
}
