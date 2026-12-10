import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramPresentationData

class AyuGramHostController: ViewController {
    let context: AccountContext
    var presentationData: PresentationData
    let content: UIView

    init(context: AccountContext, title: String, content: UIView) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.content = content
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.title = title
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Back, style: .plain, target: nil, action: nil)
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.displayNodeDidLoad()
        self.displayNode.view.addSubview(self.content)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.content.frame = CGRect(x: 0.0, y: top, width: layout.size.width, height: max(0.0, layout.size.height - top))
    }
}

let ayuGramBadgePalettes: [(String, String)] = [("8E61F2", "C9B3FF"), ("FF4D6D", "FF9EAE"), ("FF7A00", "FFC266"), ("FFD60A", "FFF3A3"), ("2ECC71", "A8F0C6"), ("00B4D8", "90E0EF"), ("3A86FF", "9DBEFF"), ("FF006E", "8338EC"), ("111111", "555555"), ("F1F1F1", "BDBDBD"), ("00F5D4", "9B5DE5"), ("E63946", "1D3557")]
