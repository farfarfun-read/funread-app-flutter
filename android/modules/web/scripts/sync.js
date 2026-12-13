import { URL } from "node:url";
import fs from "node:fs/promises";
import process from "node:process";

if (!process.env.GITHUB_ENV && !process.env.SYNC_ASSETS) {
  console.log("非 CI 或 SYNC_ASSETS 环境，取消文件复制");
  process.exit(0);
}
const FUNREAD_ASSETS_WEB_VUE_DIR = new URL(
  "../../../app/src/main/assets/web/vue",
  import.meta.url,
);
const VUE_DIST_DIR = new URL("../dist", import.meta.url);

try {
  console.log("> delete", FUNREAD_ASSETS_WEB_VUE_DIR.pathname);
  await fs.rm(FUNREAD_ASSETS_WEB_VUE_DIR, {
    force: true,
    recursive: true,
  });
  console.log("> mkdir", FUNREAD_ASSETS_WEB_VUE_DIR.pathname);
  await fs.mkdir(FUNREAD_ASSETS_WEB_VUE_DIR, { recursive: true });
  console.log("> cp dist files");
  await fs.cp(VUE_DIST_DIR, FUNREAD_ASSETS_WEB_VUE_DIR, {
    recursive: true,
  });
  console.log("> cp success");
} catch (error) {
  console.error("> sync web assets failed:", error);
  process.exit(1);
}
