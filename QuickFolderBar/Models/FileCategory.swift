import Foundation
import UniformTypeIdentifiers

package enum FileCategory: String, CaseIterable, Identifiable, Sendable {
    case folder = "文件夹", document = "文档", sheet = "表格", presentation = "演示文稿"
    case image = "图片", design = "设计文件", drawing = "工程图纸", video = "视频"
    case audio = "音频", archive = "压缩文件", code = "代码文件", application = "应用与安装包", other = "其他"

    package var id: Self { self }

    private static let extensions: [String: Self] = {
        let groups: [Self: String] = [
            .document: "pdf doc docx docm odt txt text md markdown rtf rtfd pages epub log tex",
            .sheet: "xls xlsx xlsm csv tsv numbers ods",
            .presentation: "ppt pptx pptm keynote key odp",
            .image: "png jpg jpeg jfif heic heif gif webp bmp tiff tif svg avif ico icns dng raw",
            .design: "psd psb ai sketch fig cdr xd indesign indd eps afdesign afphoto",
            .drawing: "dwg dxf step stp stl pcb pcbdoc schdoc sch kicad_pcb kicad_sch brd gerber gbr obj 3mf iges igs sldprt f3d",
            .video: "mp4 mov m4v mkv avi webm flv wmv mpg mpeg",
            .audio: "mp3 aac flac m4a aiff aif wav ogg opus wma",
            .archive: "zip rar 7z tar gz bz2 xz tgz zst lzma",
            .code: "swift py pyw js jsx ts tsx html htm xml css scss c cc cpp cxx h hpp m mm rs go java kt rb php sh zsh bash sql json yaml yml toml vue lua dart cs pl ipynb ino",
            .application: "app dmg pkg mpkg exe msi ipa apk"
        ]
        var lookup = [String: Self]()
        for (group, names) in groups {
            for name in names.split(separator: " ") { lookup[String(name)] = group }
        }
        return lookup
    }()

    static func classify(_ item: FileItem) -> Self {
        if item.isDirectory { return .folder }
        let ext = item.url.pathExtension.lowercased()
        if let category = extensions[ext] { return category }
        if item.isImage { return .image }
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .movie) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .sourceCode) { return .code }
        if type.conforms(to: .spreadsheet) { return .sheet }
        if type.conforms(to: .presentation) { return .presentation }
        if type.conforms(to: .text) { return .document }
        if type.conforms(to: .archive) { return .archive }
        if type.conforms(to: .application) { return .application }
        return .other
    }
}
