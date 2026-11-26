import SwiftUI

struct JunkView: View {
    @ObservedObject var model: ScanModel
    var body: some View {
        ItemListView(model: model, title: "Sistem Önemsizleri",
                     subtitle: "Önbellekler, günlükler, Xcode/paket yöneticisi artıkları, eski indirilenler.",
                     icon: "sparkles",
                     emptyMessage: "Önbellekler, loglar, DerivedData, npm/brew/pip önbellekleri, eski kurulum dosyaları ve daha fazlası taranır. Yeşiller varsayılan olarak seçilir.",
                     reportName: "onemsizler")
    }
}

struct DevView: View {
    @ObservedObject var model: ScanModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ItemListView(model: model, title: "Geliştirici Artıkları",
                     subtitle: "node_modules, build, target, .venv, Pods… \(settings.staleDays)+ gündür dokunulmayan projeler yeşil.",
                     icon: "chevron.left.forwardslash.chevron.right",
                     emptyMessage: "Proje klasörlerin taranır ve yeniden oluşturulabilir klasörler bulunur. Uzun süredir dokunmadığın projelerin artıkları yeşil (güvenli) işaretlenir.",
                     reportName: "gelistirici") {
            VStack(alignment: .leading, spacing: 6) {
                FolderChips(title: "Taranan klasörler:", paths: $settings.devRoots)
                HStack {
                    Text("Eski proje sayılması için:").font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: $settings.staleDays) {
                        ForEach([7, 14, 30, 60, 90, 180], id: \.self) { Text("\($0) gün").tag($0) }
                    }.labelsHidden().fixedSize().controlSize(.small)
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 10)
        }
    }
}

struct LargeFilesView: View {
    @ObservedObject var model: ScanModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ItemListView(model: model, title: "Büyük Dosyalar",
                     subtitle: "Ev klasöründeki büyük dosyalar. Kişisel olabilecekleri kırmızı gösterilir; hiçbiri otomatik seçilmez.",
                     icon: "doc.badge.ellipsis",
                     emptyMessage: "Ev klasörün baştan sona taranır ve belirlediğin boyuttan büyük dosyalar türlerine göre listelenir.",
                     reportName: "buyuk-dosyalar") {
            HStack(spacing: 14) {
                Picker("En az:", selection: $settings.largeThresholdMB) {
                    ForEach([50, 100, 200, 500, 1000, 5000], id: \.self) { mb in
                        Text(mb >= 1000 ? "\(mb / 1000) GB" : "\(mb) MB").tag(mb)
                    }
                }.fixedSize()
                Toggle("~/Library klasörünü de tara", isOn: $settings.largeIncludeLibrary)
                Spacer()
            }
            .controlSize(.small)
            .padding(.horizontal, 22).padding(.bottom, 10)
        }
    }
}

struct LeftoversView: View {
    @ObservedObject var model: ScanModel
    var body: some View {
        ItemListView(model: model, title: "Sahipsiz Artıklar",
                     subtitle: "Daha önce silinmiş uygulamalardan Library'de kalan dosyalar.",
                     icon: "puzzlepiece.extension",
                     emptyMessage: "Library klasöründeki com.firma.uygulama biçimli öğeler, kurulu uygulamalarla karşılaştırılır. Sahibi bulunamayanlar listelenir. Aynı firmanın başka uygulaması kuruluysa dokunulmaz.",
                     reportName: "sahipsiz-artiklar")
    }
}
