// 웹 화면 파일을 www/ 폴더로 복사해요. 스토어 앱(Capacitor)은 이 폴더를 앱 안에 넣어요.
// 웹(Vercel)은 지금처럼 저장소 맨 위 파일을 그대로 써요.
import { cpSync, rmSync, mkdirSync, existsSync } from "node:fs";

const files = ["index.html", "config.js", "manifest.json", "privacy.html", "terms.html", "about.html", "icons", "vendor"];
rmSync("www", { recursive: true, force: true });
mkdirSync("www");
for (const f of files) {
  if (!existsSync(f)) continue;
  cpSync(f, `www/${f}`, { recursive: true });
}
console.log("www/ 에 복사했어요:", files.join(", "));
