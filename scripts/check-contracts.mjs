#!/usr/bin/env node
/**
 * 查到（01查到）跨端桥接契约、不死壳轨道锁与内核硬风格静态门禁（check-contracts.mjs）
 *
 * 强制校验：
 * 1. window.ChaDaoBridge 19 方法 + 5 事件在 Web / iOS / Android 三端 100% 一致；
 * 2. kernel/src/ 零野生硬编码色值、零幽灵 var(--cd-*)、零外链 @import 字体、零未授权 backdrop-filter、零系统彩色 Emoji；
 * 3. kernel/dist-pack/ 存在时，pack-manifest.json 含 shellProtocolVersion >= 1、shell-tabs.json 与全量文件 SHA-256 一致；
 * 4. 不死壳防回归：双端锁定 v2/pack/ 新轨、注入 data-pure-web-shell、含看门狗与 previous 回滚、无硬编码原生底栏；
 * 5. R2 上传脚本含 --unlock-legacy-pack 旧轨冻结锁，边缘函数对 v2/pack/pack-manifest*.json 声明 no-cache。
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');

export const BRIDGE_METHODS = [
  'content.listPacks',
  'content.downloadPack',
  'content.removePack',
  'speech.intent',
  'shell.setTab',
  'shell.setTheme',
  'shell.haptic',
  'pack.status',
  'pack.checkNow',
  'pack.commitSwap',
  'pack.bootHealthy',
  'pack.bootFailed',
  'pack.setChannel',
  'pack.clearCache',
  'auth.signIn',
  'auth.getSession',
  'auth.setSession',
  'auth.signOut',
  'shell.openExternal',
  'shell.exitApp',
  'sys.setReminder',
  'sys.shareImage',
  'sys.importLegacyData',
  'storage.get',
  'storage.set',
  'sys.clipboard',
  'sys.openSettings',
];

export const BRIDGE_EVENTS = [
  'speech.state',
  'shell.tabSelected',
  'shell.backPressed',
  'shell.openRoute',
  'pack.readyToSwap',
];

function parseDefinedTokens(cssText) {
  const set = new Set();
  const re = /(--cd-[a-zA-Z0-9-]+)\s*:/g;
  let m;
  while ((m = re.exec(cssText)) !== null) set.add(m[1]);
  return set;
}

function walk(dir, exts, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name.startsWith('.') || e.name === 'node_modules' || e.name === 'dist-pack') continue;
    const full = path.join(dir, e.name);
    if (e.isDirectory()) walk(full, exts, out);
    else if (e.isFile() && exts.has(path.extname(e.name))) out.push(full);
  }
  return out;
}

function readRel(rel) {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
}

function checkBridgeFile(label, relPath, requiredTokens, errors) {
  const full = path.join(ROOT, relPath);
  if (!fs.existsSync(full)) {
    errors.push(`[${label}] 缺少桥接文件: ${relPath}`);
    return false;
  }
  const text = fs.readFileSync(full, 'utf8');
  for (const tok of requiredTokens) {
    if (!text.includes(`"${tok}"`) && !text.includes(`'${tok}'`)) {
      errors.push(`[${label}] ${relPath} 缺少契约方法/事件声明: ${tok}`);
    }
  }
  return true;
}

function checkKernelStyleAndEmoji(definedTokens, errors) {
  const kernelSrc = path.join(ROOT, 'kernel', 'src');
  if (!fs.existsSync(kernelSrc)) return 0;
  const files = walk(kernelSrc, new Set(['.css', '.ts', '.tsx', '.js', '.mjs']));
  const hexRe = /#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b/g;
  const fnRe = /\b(?:rgba?|hsla?)\s*\(/gi;
  const varRe = /var\(\s*(--cd-[a-zA-Z0-9-]+)\b/g;
  const importUrlRe = /@import\s+url\s*\(\s*['"]?https?:/i;
  const blurRe = /backdrop-filter\s*:\s*blur\(/i;
  const emojiRe = /[\u{1F300}-\u{1FAFF}\u26A0\u2705\u274C]/u;

  for (const file of files) {
    const rel = path.relative(ROOT, file).split(path.sep).join('/');
    if (rel === 'kernel/src/styles/tokens.css') continue;
    // 共用目录的分类色由寻到生成，内容由 check-shared-ui 逐字节核对
    if (rel === 'kernel/src/shared/bible-catalog/bible-catalog-colors.css') continue;
    if (rel.endsWith('share-card-canvas.ts')) continue;
    const raw = fs.readFileSync(file, 'utf8');
    const clean = raw
      .replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '))
      .replace(/(^|[^:\\])\/\/[^\n]*/gm, '$1');

    if (importUrlRe.test(clean)) {
      errors.push(`[style] ${rel} 禁止外链 @import 字体`);
    }
    if (blurRe.test(clean)) {
      errors.push(`[style] ${rel} 禁止未授权 backdrop-filter: blur(...)`);
    }

    const lines = clean.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      if (emojiRe.test(line)) {
        errors.push(`[emoji] ${rel}:${i + 1} 禁止使用系统 Emoji，请改用 SF 单色 SVG`);
      }
      let m;
      hexRe.lastIndex = 0;
      while ((m = hexRe.exec(line)) !== null) {
        const prev = m.index > 0 ? line[m.index - 1] : '';
        if (prev === '&' || prev === '/' || /[a-zA-Z0-9_-]/.test(prev)) continue;
        errors.push(`[style] ${rel}:${i + 1} 禁止硬编码色值 ${m[0]}`);
      }
      fnRe.lastIndex = 0;
      while ((m = fnRe.exec(line)) !== null) {
        errors.push(`[style] ${rel}:${i + 1} 禁止硬编码色值函数 ${m[0]}...)`);
      }
      varRe.lastIndex = 0;
      while ((m = varRe.exec(line)) !== null) {
        if (!definedTokens.has(m[1])) {
          errors.push(`[style] ${rel}:${i + 1} 引用未定义的幽灵变量 ${m[1]}`);
        }
      }
    }
  }
  return files.length;
}

function checkImmortalShellContracts(errors) {
  const iosCore = readRel('ios/ChaDao/Sources/PackStoreCore/PackStoreCore.swift');
  const iosShell = readRel('ios/ChaDao/Sources/ChaDaoWebShell.swift');
  const iosApp = readRel('ios/ChaDao/Sources/ChaDaoApp.swift');
  const iosContent = readRel('ios/ChaDao/Sources/Content.swift');
  const iosPbxproj = readRel('ios/ChaDao.xcodeproj/project.pbxproj');
  const iosPrivacy = readRel('ios/ChaDao/Resources/PrivacyInfo.xcprivacy');
  const iosInfoPlist = readRel('ios/ChaDao/Info.plist');
  const iosSpeech = readRel('ios/ChaDao/Sources/Speech.swift');
  const androidEngine = readRel('android/app/src/main/java/app/joshlabs/chadao/PackStoreEngine.kt');
  const androidPackStore = readRel('android/app/src/main/java/app/joshlabs/chadao/PackStore.kt');
  const androidShell = readRel('android/app/src/main/java/app/joshlabs/chadao/ChaDaoWebShell.kt');
  const androidContent = readRel('android/app/src/main/java/app/joshlabs/chadao/Content.kt');
  const androidManifest = readRel('android/app/src/main/AndroidManifest.xml');
  const uploadScript = readRel('scripts/upload-app-pack-r2.mjs');
  const edgeFn = readRel('cd-site/functions/[[path]].js');

  if (!iosPrivacy.includes('NSPrivacyAccessedAPICategoryUserDefaults') || !iosPbxproj.includes('PrivacyInfo.xcprivacy')) {
    errors.push('[immortal-ios] 缺少 PrivacyInfo.xcprivacy 或未注册到 ChaDao.xcodeproj/project.pbxproj');
  }
  if (!iosInfoPlist.includes('NSPhotoLibraryAddUsageDescription') || !iosInfoPlist.includes('$(MARKETING_VERSION)') || !iosInfoPlist.includes('$(CURRENT_PROJECT_VERSION)')) {
    errors.push('[immortal-ios] Info.plist 缺少 NSPhotoLibraryAddUsageDescription 或 $(MARKETING_VERSION)/$(CURRENT_PROJECT_VERSION)');
  }
  if (!iosSpeech.includes('interruptionNotification') || !iosSpeech.includes('routeChangeNotification')) {
    errors.push('[immortal-ios] Speech.swift 缺少音频中断或耳机拔出 routeChange 监听');
  }
  if (!iosCore.includes('v2/pack/') || !iosCore.includes('rollbackUnhealthyActiveBundle') || !iosCore.includes('previousDir')) {
    errors.push('[immortal-ios] PackStoreCore.swift 缺少 v2/pack/ 轨道、previousDir 或看门狗回滚逻辑');
  }
  if (!iosCore.includes('https://chadao-4fi.pages.dev/v2/pack/') || !iosCore.includes('https://chadao-4fi.pages.dev/v2-static/pack/') || iosCore.includes('https://cd.askbible.me/web/')) {
    errors.push('[immortal-ios] PackStoreCore.swift 必须包含 Pages v2/pack 与 v2-static/pack 四源容灾且严禁回退 cd.askbible.me/web/');
  }
  if (!iosCore.includes('verifySignature')) {
    errors.push('[immortal-ios] PackStoreCore.swift 缺少 ECDSA P-256 verifySignature 清单验签');
  }
  if (!iosContent.includes('safeDestination')) {
    errors.push('[immortal-ios] Content.swift 缺少 safeDestination 路径穿越防护');
  }
  if (!iosCore.includes('cold_boot_crash_loop_2x')) {
    errors.push('[immortal-ios] PackStoreCore.swift 缺少连续 2 次冷启动崩溃循环熔断 (cold_boot_crash_loop_2x)');
  }
  if (!iosShell.includes('data-pure-web-shell') || !iosShell.includes('6.0') || !iosShell.includes('webViewWebContentProcessDidTerminate')) {
    errors.push('[immortal-ios] ChaDaoWebShell.swift 缺少 data-pure-web-shell、6s 看门狗或进程崩溃熔断');
  }
  if (!iosShell.includes('!target.isMainFrame') || !iosShell.includes('Accept-Ranges') || !iosShell.includes('mediaTypesRequiringUserActionForPlayback') || !iosShell.includes('didFailProvisionalNavigation') || !iosShell.includes('runJavaScriptAlertPanelWithMessage') || !iosShell.includes('dismantleUIView')) {
    errors.push('[immortal-ios] ChaDaoWebShell.swift 缺少 iframe 放行、Range 206、免手势播放、加载兜底、JS弹窗或 dismantleUIView');
  }
  if (!iosApp.includes('NSUserActivityTypeBrowsingWeb')) {
    errors.push('[immortal-ios] ChaDaoApp.swift 缺少 Universal Link onContinueUserActivity(NSUserActivityTypeBrowsingWeb)');
  }
  if (iosShell.includes('private var nativeTabBar')) {
    errors.push('[immortal-ios] ChaDaoWebShell.swift 必须保持 A1 零业务 UI，禁止保留 nativeTabBar');
  }

  if (!androidEngine.includes('v2/pack/') || !androidEngine.includes('rollbackUnhealthyActiveBundle') || !androidEngine.includes('previousDir')) {
    errors.push('[immortal-android] PackStoreEngine.kt 缺少 v2/pack/ 轨道、previousDir 或看门狗回滚逻辑');
  }
  if (!androidEngine.includes('https://chadao-4fi.pages.dev/v2/pack/') || !androidEngine.includes('https://chadao-4fi.pages.dev/v2-static/pack/') || androidEngine.includes('https://cd.askbible.me/web/')) {
    errors.push('[immortal-android] PackStoreEngine.kt 必须包含 Pages v2/pack 与 v2-static/pack 四源容灾且严禁回退 cd.askbible.me/web/');
  }
  if (!androidEngine.includes('verifySignature') || !androidEngine.includes('refused_http_downgrade')) {
    errors.push('[immortal-android] PackStoreEngine.kt 缺少 ECDSA verifySignature 或 refused_http_downgrade 防降级校验');
  }
  if (!androidPackStore.includes('hostUpgradeNeeded')) {
    errors.push('[immortal-android] PackStore.kt toJson 缺少 hostUpgradeNeeded 字段映射');
  }
  if (!androidContent.includes('safeDest')) {
    errors.push('[immortal-android] Content.kt 缺少 safeDest 路径穿越防护');
  }
  if (!androidEngine.includes('cold_boot_crash_loop_2x')) {
    errors.push('[immortal-android] PackStoreEngine.kt 缺少连续 2 次冷启动崩溃循环熔断 (cold_boot_crash_loop_2x)');
  }
  if (!androidShell.includes('data-pure-web-shell') || !androidShell.includes('6_000L') || !androidShell.includes('onRenderProcessGone')) {
    errors.push('[immortal-android] ChaDaoWebShell.kt 缺少 data-pure-web-shell、6s 看门狗或进程崩溃熔断');
  }
  if (!androidShell.includes('!request.isForMainFrame') || !androidShell.includes('onShowFileChooser') || !androidShell.includes('UpdateDialog') || !androidShell.includes('isHostResumed') || !androidShell.includes('onReceivedError') || !androidShell.includes('onShowCustomView') || !androidShell.includes('setDownloadListener')) {
    errors.push('[immortal-android] ChaDaoWebShell.kt 缺少 iframe 放行、onShowFileChooser、UpdateDialog、isHostResumed、onReceivedError、onShowCustomView 或 setDownloadListener');
  }
  if (!androidManifest.includes('configChanges') || !androidManifest.includes('pathPrefix="/s"') || !androidManifest.includes('RECEIVE_BOOT_COMPLETED') || !androidManifest.includes('BootReminderReceiver')) {
    errors.push('[immortal-android] AndroidManifest.xml 缺少 configChanges、/s 短链、RECEIVE_BOOT_COMPLETED 或 BootReminderReceiver');
  }
  if (androidShell.includes('SHELL_TABS')) {
    errors.push('[immortal-android] ChaDaoWebShell.kt 必须保持 A1 零业务 UI，禁止保留硬编码底栏 SHELL_TABS');
  }

  if (!uploadScript.includes('--unlock-legacy-pack') || !uploadScript.includes('Cache-Control')) {
    errors.push('[track-lock] scripts/upload-app-pack-r2.mjs 缺少 --unlock-legacy-pack 旧轨冻结硬锁或 Cache-Control 头设置');
  }
  if (!edgeFn.includes("'v2/pack/pack-manifest.json'") || !edgeFn.includes("'v2/pack/pack-manifest-preview.json'")) {
    errors.push('[edge-cache] cd-site/functions/[[path]].js 缺少 v2/pack/pack-manifest*.json 的 no-cache 规则');
  }
}

function checkOpenWebContracts(errors) {
  const appMeta = readRel('scripts/site_builder/app_and_meta.py');
  for (const bot of ['GPTBot', 'ClaudeBot', 'PerplexityBot', 'Google-Extended']) {
    if (!appMeta.includes(bot)) {
      errors.push(`[open-web] scripts/site_builder/app_and_meta.py robots.txt 缺少 ${bot} 放行规则`);
    }
  }
  if (!appMeta.includes('Allow: /')) {
    errors.push('[open-web] scripts/site_builder/app_and_meta.py robots.txt 缺少 Allow: /');
  }
  if (appMeta.includes('Access-Control-Allow-Origin: *')) {
    errors.push('[open-web] _headers 不得重复声明 Access-Control-Allow-Origin: *');
  }
  if (!appMeta.includes('Content-Type: text/markdown; charset=utf-8')) {
    errors.push('[open-web] _headers 模板缺少 Markdown 直出 Content-Type 声明');
  }
  if (!appMeta.includes('/account\n') && !appMeta.includes('"/account"')) {
    errors.push('[open-web] _headers 模板缺少 /account 安全隔离规则');
  }
  if (!appMeta.includes("frame-ancestors 'none'")) {
    errors.push("[open-web] _headers 模板缺少 /account 专属 frame-ancestors 'none'");
  }
  if (!appMeta.includes('apple-app-site-association') || !appMeta.includes('assetlinks.json')) {
    errors.push('[open-web] scripts/site_builder/app_and_meta.py 缺少通用深链 AASA 或 assetlinks.json');
  }

  for (const pubFile of [
    'scripts/site_builder/common.py',
    'scripts/site_builder/index_and_cuv.py',
    'scripts/site_builder/lessons_patch.py',
    'kernel/index.html',
  ]) {
    const txt = readRel(pubFile);
    if (/noindex|X-Frame-Options|frame-ancestors/i.test(txt)) {
      errors.push(`[open-web] 公开模板 ${pubFile} 禁止出现 noindex / X-Frame-Options / frame-ancestors`);
    }
  }

  const lessonsPatch = readRel('scripts/site_builder/lessons_patch.py');
  if (lessonsPatch.includes('{SITE}/mcp')) {
    errors.push('[open-web] lessons_patch.py 的 mcp-server 必须指向可用的 Worker URL，不得使用 {SITE}/mcp');
  }

  for (const fnFile of [
    'cd-site/functions/[[path]].js',
    'cd-site/functions/oembed.js',
    'cd-site/functions/mcp.js',
  ]) {
    const txt = readRel(fnFile);
    if (!txt || !/access-control-allow-origin/i.test(txt)) {
      errors.push(`[open-web] ${fnFile} 缺少 Access-Control-Allow-Origin: * 响应头`);
    }
  }

  for (const embedFile of ['kernel/src/main.ts', 'scripts/site.js']) {
    if (!readRel(embedFile).includes('data-embed')) {
      errors.push(`[open-web] ${embedFile} 缺少 data-embed 纯净嵌入模式支持`);
    }
  }
}

function main() {
  const errors = [];
  const tokensPath = path.join(ROOT, 'scripts', 'tokens.css');
  if (!fs.existsSync(tokensPath)) {
    console.error('[check-contracts] 缺少唯一色彩真源 scripts/tokens.css');
    process.exit(1);
  }
  const definedTokens = parseDefinedTokens(fs.readFileSync(tokensPath, 'utf8'));
  const kernelTokensPath = path.join(ROOT, 'kernel', 'src', 'styles', 'tokens.css');
  if (fs.existsSync(kernelTokensPath)) {
    const kTokens = parseDefinedTokens(fs.readFileSync(kernelTokensPath, 'utf8'));
    for (const t of kTokens) definedTokens.add(t);
  }

  const allTokens = [...BRIDGE_METHODS, ...BRIDGE_EVENTS];
  const checked = [];
  if (checkBridgeFile('Web', 'kernel/src/bridge/contract.ts', allTokens, errors)) checked.push('Web');
  if (checkBridgeFile('iOS', 'ios/ChaDao/Sources/ChaDaoBridge.swift', allTokens, errors)) checked.push('iOS');
  if (checkBridgeFile('Android', 'android/app/src/main/java/app/joshlabs/chadao/ChaDaoBridge.kt', allTokens, errors)) checked.push('Android');

  const scannedKernel = checkKernelStyleAndEmoji(definedTokens, errors);
  checkImmortalShellContracts(errors);
  checkOpenWebContracts(errors);

  const distPack = path.join(ROOT, 'kernel', 'dist-pack');
  if (fs.existsSync(distPack)) {
    try {
      execFileSync(process.execPath, [path.join(ROOT, 'scripts', 'build-app-pack.mjs'), '--dir', distPack, '--check'], {
        cwd: ROOT,
        stdio: 'pipe',
      });
    } catch (e) {
      errors.push(`[pack] ${(e.stderr || e.stdout || e.message).toString().trim()}`);
    }
  }

  if (errors.length) {
    console.error(`[check-contracts] FAIL (${errors.length} 项违规):`);
    for (const err of errors.slice(0, 40)) console.error(`  - ${err}`);
    process.exit(1);
  }
  console.log(
    `[check-contracts] PASS: 桥接端 [${checked.join(', ')}] ${BRIDGE_METHODS.length}方法+${BRIDGE_EVENTS.length}事件对齐，不死壳契约通过，扫描 kernel ${scannedKernel} 个，令牌 ${definedTokens.size} 项。`
  );
}

main();
