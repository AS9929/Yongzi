// Copyright © 2026 Max
// 用 UIKit 的文件选取器选字体包。
import UIKit
import UniformTypeIdentifiers

@MainActor
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    private var completion: (([URL]) -> Void)?

    /// 从当前最上层的界面弹出选取器。选文件时可以多选，点文件夹是进入它。
    /// 选文件夹要单独弹一次：两种一起允许时，点文件夹会变成选中它，进不去也选不到里面的文件。
    func present(folders: Bool = false, completion: @escaping ([URL]) -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard
            let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
                ?? scenes.first?.windows.first,
            var top = window.rootViewController
        else { return }
        while let next = top.presentedViewController { top = next }
        // 文件让系统复制进应用再交过来。直接读原位置依赖系统临时发的访问权限，
        // 自签安装的应用不一定拿得到，复制一份最稳妥，用完会删掉。
        // 文件夹不能复制，系统会直接报错，只能读原位置。
        let picker =
            folders
            ? UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            : UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.allowsMultipleSelection = !folders
        picker.delegate = self
        self.completion = completion
        top.present(picker, animated: true)
    }

    func documentPicker(
        _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
        completion?(urls)
        completion = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion = nil
    }
}
