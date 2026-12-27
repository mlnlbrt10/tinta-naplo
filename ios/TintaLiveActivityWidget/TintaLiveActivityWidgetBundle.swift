import SwiftUI
import WidgetKit

@main
struct TintaLiveActivityWidgetBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      TintaLessonLiveActivityWidget()
    }
  }
}
