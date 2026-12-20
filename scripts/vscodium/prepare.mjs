import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [source, version, mode] = process.argv.slice(2);
assert(source && /^\d+\.\d+\.\d+$/.test(version) && (!mode || mode === '--check'),
    'Usage: node prepare.mjs <vscode-source> <version> [--check]');

const readJson = path => JSON.parse(readFileSync(join(source, path), 'utf8'));
assert.equal(readJson('package.json').version, version, 'Source version does not match the tag');

const product = readJson('product.json');
assert(Array.isArray(product.builtInExtensions), 'Missing upstream built-in extension list');
assert(['Code - OSS', 'VSCodium Extras'].includes(product.nameShort), 'Unexpected upstream product');

const debuggerExtensions = new Set([
    'ms-vscode.js-debug',
    'ms-vscode.js-debug-companion',
    'ms-vscode.vscode-js-profile-table'
]);
const builtInExtensions = product.builtInExtensions.filter(extension => debuggerExtensions.has(extension.name));
assert(builtInExtensions.some(extension => extension.name === 'ms-vscode.js-debug'), 'Missing JavaScript debugger');
for (const extension of builtInExtensions) {
    assert(/^https:\/\/github\.com\/microsoft\/vscode-js-(?:debug|debug-companion|profile-visualizer)$/.test(extension.repo));
    assert(/^\d+\.\d+\.\d+$/.test(extension.version), `Unexpected debugger version: ${extension.version}`);
    assert(/^[a-f0-9]{64}$/.test(extension.sha256), `Unpinned extension: ${extension.name}`);
    extension.vsix = `.build/extras-downloads/${extension.name}.${extension.version}.vsix`;
}

const overrides = {
    nameShort: 'VSCodium Extras',
    nameLong: 'VSCodium Extras',
    applicationName: 'codium-extras',
    dataFolderName: '.codium-extras',
    sharedDataFolderName: '.codium-extras-shared',
    urlProtocol: 'codium-extras',
    win32MutexName: 'codium-extras',
    win32DirName: 'VSCodium Extras',
    win32NameVersion: 'VSCodium Extras',
    win32RegValueName: 'VSCodiumExtras',
    win32AppUserModelId: 'Extras.VSCodium',
    win32ShellNameShort: 'VSCodium E&xtras',
    reportIssueUrl: 'https://github.com/CYoJkoY/extras-/issues',
    enableTelemetry: false,
    enabledTelemetryLevels: { usage: false, error: false },
    builtInExtensions,
    extensionsGallery: {
        serviceUrl: 'https://open-vsx.org/vscode/gallery',
        itemUrl: 'https://open-vsx.org/vscode/item',
        latestUrlTemplate: 'https://open-vsx.org/vscode/gallery/{publisher}/{name}/latest',
        controlUrl: 'https://raw.githubusercontent.com/EclipseFdn/publish-extensions/refs/heads/master/extension-control/extensions.json'
    },
    defaultChatAgent: {
        extensionId: 'extras.disabled-completions',
        chatExtensionId: 'extras.disabled-chat',
        provider: {
            default: { id: 'extras-disabled', name: '' },
            enterprise: { id: 'extras-disabled-enterprise', name: '' }
        },
        providerScopes: []
    }
};

for (const key of [
    'agentsTelemetryAppName', 'aiConfig', 'appCenter', 'builtInExtensionsEnabledWithAutoUpdates',
    'crashReporter', 'electronArtifactFeed', 'nodejsArtifactFeed', 'tasConfig', 'target',
    'trustedExtensionAuthAccess', 'updateUrl', 'voiceWsUrl', 'webBuiltInExtensions',
    'webviewContentExternalBaseUrlTemplate', 'win32VersionedUpdate'
]) {
    delete product[key];
}
Object.assign(product, overrides);

function changeSource(path, pattern, replacement) {
    const file = join(source, path);
    const content = readFileSync(file, 'utf8');
    assert.equal([...content.matchAll(pattern)].length, 1, `Expected exactly one patch site in ${path}`);
    if (mode !== '--check') {
        writeFileSync(file, content.replace(pattern, replacement));
    }
}

changeSource('src/vs/platform/telemetry/common/telemetryService.ts',
    /('default': TelemetryConfiguration\.)ON\b/g, '$1OFF');
changeSource('src/vs/platform/agentHost/common/agentHostSchema.ts',
    /(default: TelemetryConfiguration\.)ON\b/g, '$1OFF');
changeSource('src/vs/workbench/services/assignment/common/assignmentService.ts',
    /('workbench\.enableExperiments': \{[^}]*?'default': )true,/g, '$1false,');
changeSource('src/vs/workbench/contrib/chat/browser/chat.shared.contribution.ts',
    /(\[ChatAIDisabledSettingId\]: \{[^}]*?default: )false,/g, '$1true,');
changeSource('src/vs/platform/telemetry/common/1dsAppender.ts',
    /\bhttps:\/\/mobile\.events\.data\.microsoft\.com(?=\/OneCollector\/1\.0)/g, 'https://telemetry.invalid');
changeSource('src/vs/platform/telemetry/common/1dsAppender.ts',
    /\bhttps:\/\/mobile\.events\.data\.microsoft\.com(?=\/ping)/g, 'https://telemetry.invalid');
changeSource('src/vs/platform/agentHost/node/agentHostMain.ts',
    /^\s+providerService\.registerProvider\(instantiationService\.createInstance\(CopilotAgent, [^\r\n]+\r?\n/gm, '\n');
changeSource('build/gulpfile.vscode.ts',
    /^\s+compileCopilotExtensionBuildTask,\r?\n/gm, '\n');
changeSource('build/gulpfile.vscode.ts',
    /^\s+ensureCopilotPlatformPackage\(platform, arch\);\r?\n\s+const copilotRuntimePrebuilds = [^\r\n]+\r?\n/gm, '\n');
changeSource('build/gulpfile.vscode.ts',
    /merge\(cleanedDeps, copilotRuntimePrebuilds, osProxyResolverPlatformPackage\)/g,
    "merge(cleanedDeps, osProxyResolverPlatformPackage)\n\t\t\t.pipe(filter(['**', '!**/node_modules/@microsoft/copilot-sdk-*/**', '!**/node_modules/@github/copilot*/**'], { dot: true }))");
changeSource('build/gulpfile.vscode.ts',
    /^\s+json\.copilotVersions = \{[\s\S]+?^\s+\};\r?\n/gm, '\n');
changeSource('build/gulpfile.vscode.ts',
    /'CompanyName': 'Microsoft Corporation',/g, "'CompanyName': 'extras-',");
changeSource('build/lib/electron.ts',
    /return fetch\(url\);/g,
    'return new Response(Readable.toWeb(fs.createReadStream(path.join(root, ".build", "extras-downloads", path.basename(fileName)))) as ReadableStream<Uint8Array>);');
changeSource('build/lib/electron.ts',
    /companyName: 'Microsoft Corporation',/g, "companyName: 'extras-',");

if (mode === '--check') {
    process.stdout.write(`${JSON.stringify(product, null, 2)}\n`);
} else {
    writeFileSync(join(source, 'product.json'), `${JSON.stringify(product, null, 2)}\n`);
}
