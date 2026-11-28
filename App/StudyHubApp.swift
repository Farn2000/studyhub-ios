// Host app for the widget. It has nothing of its own to show: it explains how to add the widget, and when a widget is
// tapped (widgetURL = the StudyHub web address) it passes that address on to Safari, where the web app lives.
import SwiftUI
import UIKit

@main
struct StudyHubApp: App {
    var body: some Scene {
        WindowGroup {
            HelpView()
                .onOpenURL { url in
                    if url.scheme == "https" { UIApplication.shared.open(url) }
                }
        }
    }
}

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("StudyHub Widget").font(.largeTitle.bold())
                Text("วิดเจ็ตบอกคาบถัดไป ห้อง เวลา งานใกล้ส่ง และวันสอบ บนหน้าจอโฮมและหน้าจอล็อก")
                    .foregroundStyle(.secondary)
                Step(n: 1, title: "เพิ่มวิดเจ็ต", text: "กดค้างที่หน้าจอโฮม > ปุ่มแก้ไข (มุมซ้ายบน) > เพิ่มวิดเจ็ต > ค้นหา StudyHub > เลือกขนาด")
                Step(n: 2, title: "ใส่ลิงก์เข้าใช้", text: "กดค้างที่วิดเจ็ต > แก้ไขวิดเจ็ต > วางลิงก์เข้า StudyHub ที่ได้รับ (ลิงก์ที่มี ?token=… ต่อท้าย)")
                Step(n: 3, title: "หน้าจอล็อก", text: "กดค้างที่หน้าจอล็อก > ปรับแต่ง > หน้าจอล็อก > กดช่องวิดเจ็ต > StudyHub แล้วใส่ลิงก์แบบเดียวกัน")
                Text("วิดเจ็ตอัปเดตเองประมาณทุก 15 นาที และเปลี่ยนคาบถัดไปให้ตอนคาบเริ่ม/จบ แตะวิดเจ็ตเพื่อเปิด StudyHub")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }
}

struct Step: View {
    let n: Int, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).frame(width: 30, height: 30)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
        }
    }
}
