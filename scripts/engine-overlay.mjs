import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, readFileSync, writeFileSync, readdirSync } from "node:fs";
import { prepareRuntimeOverlay } from "./engine-overlay/prepare-runtime.mjs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createHash } from "node:crypto";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const output = path.join(root, ".tools/engine-overlay-linux");
const go = process.env.SDRIVE_GO || "go";
const run = (args, cwd = root) => execFileSync(go, args, { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
mkdirSync(output, { recursive: true });
const rclone = JSON.parse(run(["mod", "download", "-json", "github.com/rclone/rclone@v1.76.0"]));
const smb = JSON.parse(run(["mod", "download", "-json", "github.com/cloudsoda/go-smb2@v0.0.0-20260918041005-0c5d69b69701"]));
if (rclone.Sum !== "h1:Gabl7KmhxyOXyMtFNA/s6wZ3LZ/2x0NP7xZLNEW3Guo=") throw Error("Invalid rclone source checksum");
const expected = readFileSync(path.join(rclone.Dir, "go.sum"), "utf8").split("\n").find(line => line.startsWith(`github.com/cloudsoda/go-smb2 ${smb.Version} `))?.split(" ")[2];
if (!expected || smb.Sum !== expected) throw Error("Invalid SMB source checksum");
const rcloneDir = path.join(output, `rclone-${rclone.Version}`), smbDir = path.join(output, `go-smb2-${smb.Version}`);
// Copied module trees retain read-only modes, so unlock only our private build workspace.
execFileSync("chmod", ["-R", "u+rwX", output]);
cpSync(rclone.Dir, rcloneDir, { recursive: true, force: true });
cpSync(smb.Dir, smbDir, { recursive: true, force: true });
// Work on private writable module files; verified upstream modules stay unchanged.
const modFile = path.join(output, "build.mod");
const pins = readFileSync(path.join(root, "scripts/engine-overlay/dependency-updates.sum"), "utf8");
const requirements = pins.trim().split(/\r?\n/).map(line => line.split(" "))
  .filter(([, version]) => !version.endsWith("/go.mod"))
  .map(([name, version]) => `-require=${name}@${version}`);
writeFileSync(modFile, readFileSync(path.join(rclone.Dir, "go.mod")));
writeFileSync(path.join(output, "build.sum"), readFileSync(path.join(rclone.Dir, "go.sum"), "utf8") + pins);
run(["mod", "edit", "-modfile", modFile, `-replace=github.com/cloudsoda/go-smb2=${smbDir}`, ...requirements]);
const Replace = {}, digest = createHash("sha256");
for (const [dir, prefix, names] of [[smbDir, "", ["smb_transport", "smb_transport_test"]], [rcloneDir, "backend/smb", ["transport_command", "transport_command_test"]]]) {
  for (const name of names) {
    const source = path.join(root, "scripts/engine-overlay", `${name}.go.in`);
    Replace[path.join(dir, prefix, `${name}.go`)] = source;
    digest.update(name).update(readFileSync(source));
  }
}
const overlay = path.join(output, "overlay.json");
Object.assign(Replace, prepareRuntimeOverlay(rcloneDir, path.join(output, "runtime")));
for (const name of readdirSync(path.join(root, "scripts/engine-overlay")).sort()) {
  digest.update(name).update(readFileSync(path.join(root, "scripts/engine-overlay", name)));
}
writeFileSync(overlay, JSON.stringify({ Replace }));
if (process.argv.includes("--test")) {
  run(["test", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "./vfs", "-run", "^TestCachedReadRefreshesEmptyFileBeforeCheckingEOF$|^TestRWFileHandle", "-count=1", "-timeout=60s"], rcloneDir);
  run(["test", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "./vfs/vfscache", "-run", "^TestCacheRename|^TestCacheReplacement", "-count=1", "-timeout=60s"], rcloneDir);
  run(["test", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "./fs/accounting", "./fs/fshttp", "-run", "^TestNetwork", "-count=1"], rcloneDir);
  run(["test", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "github.com/cloudsoda/go-smb2", "-run", "^TestShareTransportEncryption$", "-count=1"], rcloneDir);
  run(["test", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "./backend/smb", "-run", "^TestTransportCommand", "-count=1"], rcloneDir);
}
const binary = path.join(root, ".tools/rclone/rclone");
mkdirSync(path.dirname(binary), { recursive: true });
run(["build", "-mod=readonly", "-modfile", modFile, "-overlay", overlay, "-trimpath", "-ldflags", "-s -w -X github.com/rclone/rclone/fs.Version=v1.76.0", "-o", binary, "."], rcloneDir);
writeFileSync(path.join(root, ".tools/rclone/build.json"), JSON.stringify({ sourceSum: rclone.Sum, overlayDigest: digest.digest("hex"), compiler: run(["env", "GOVERSION"]).trim(), sha256: createHash("sha256").update(readFileSync(binary)).digest("hex") }, null, 2));
console.log("Verified Linux engine ready.");
