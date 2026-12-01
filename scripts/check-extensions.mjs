import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repositoryRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const extensionsRoot = path.join(repositoryRoot, 'extensions');

let hasError = false;

function fail(message) {
  console.error(`Extension validation failed: ${message}`);
  hasError = true;
  process.exitCode = 1;
}

function readJson(filePath, label) {
  try {
    return JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch (error) {
    fail(`${label} is not valid JSON: ${error.message}`);
    return null;
  }
}

const extensionDirs = fs
  .readdirSync(extensionsRoot, { withFileTypes: true })
  .filter((entry) => entry.isDirectory())
  .map((entry) => entry.name)
  .sort();

if (extensionDirs.length === 0) {
  fail('No extension directories found under extensions/.');
}

for (const extName of extensionDirs) {
  const extDir = path.join(extensionsRoot, extName);
  const manifestPath = path.join(extDir, 'extension.json');

  if (!fs.existsSync(manifestPath)) {
    fail(`extensions/${extName}/extension.json is missing.`);
    continue;
  }

  const manifest = readJson(manifestPath, `extensions/${extName}/extension.json`);
  if (!manifest) {
    continue;
  }

  if (manifest.manifest_version !== 2) {
    fail(`extensions/${extName}/extension.json must use manifest_version 2.`);
  }

  if (typeof manifest.name !== 'string' || manifest.name.trim() === '') {
    fail(`extensions/${extName}/extension.json is missing a valid name.`);
  }

  for (const [className, relPath] of Object.entries(manifest.AutoloadClasses ?? {})) {
    const absPath = path.join(extDir, relPath);
    if (!fs.existsSync(absPath)) {
      fail(`extensions/${extName}: AutoloadClasses target for ${className} not found (${relPath}).`);
    }
  }

  for (const [ns, relDir] of Object.entries(manifest.AutoloadNamespaces ?? {})) {
    const absDir = path.join(extDir, relDir);
    if (!fs.existsSync(absDir) || !fs.statSync(absDir).isDirectory()) {
      fail(`extensions/${extName}: AutoloadNamespaces directory for ${ns} not found (${relDir}).`);
    }
  }

  for (const relPath of manifest.ServiceWiringFiles ?? []) {
    if (!fs.existsSync(path.join(extDir, relPath))) {
      fail(`extensions/${extName}: ServiceWiringFiles target not found (${relPath}).`);
    }
  }

  for (const [domain, dirs] of Object.entries(manifest.MessagesDirs ?? {})) {
    const dirList = Array.isArray(dirs) ? dirs : [dirs];
    for (const relDir of dirList) {
      const absDir = path.join(extDir, relDir);
      if (!fs.existsSync(absDir) || !fs.statSync(absDir).isDirectory()) {
        fail(`extensions/${extName}: MessagesDirs directory for ${domain} not found (${relDir}).`);
        continue;
      }

      const jsonFiles = fs.readdirSync(absDir).filter((f) => f.endsWith('.json'));
      if (jsonFiles.length === 0) {
        fail(`extensions/${extName}: MessagesDirs directory ${relDir} has no JSON files.`);
      }
      for (const jsonFile of jsonFiles) {
        readJson(path.join(absDir, jsonFile), `extensions/${extName}/${relDir}/${jsonFile}`);
      }
    }
  }

  const resourceBase = manifest.ResourceFileModulePaths?.localBasePath ?? '';
  for (const [modName, modDef] of Object.entries(manifest.ResourceModules ?? {})) {
    for (const field of ['styles', 'scripts', 'packageFiles']) {
      const files = modDef[field];
      if (!files) {
        continue;
      }
      const list = Array.isArray(files) ? files : [files];
      for (const item of list) {
        const relFile = typeof item === 'string' ? item : item?.name;
        if (!relFile) {
          continue;
        }
        const absFile = path.join(extDir, resourceBase, relFile);
        if (!fs.existsSync(absFile)) {
          fail(`extensions/${extName}: ResourceModule ${modName} ${field} file not found (${relFile}).`);
        }
      }
    }
  }
}

// Verify TempUserWords word lists contain usable entries
for (const wordList of ['adjectives.txt', 'nouns.txt']) {
  const filePath = path.join(extensionsRoot, 'TempUserWords', 'data', wordList);
  if (!fs.existsSync(filePath)) {
    fail(`extensions/TempUserWords/data/${wordList} is missing.`);
    continue;
  }
  const entries = fs
    .readFileSync(filePath, 'utf8')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line !== '' && !line.startsWith('#'));
  if (entries.length === 0) {
    fail(`extensions/TempUserWords/data/${wordList} has no usable entries.`);
  }
}

if (!hasError) {
  console.log(`Validated ${extensionDirs.length} extensions cleanly: ${extensionDirs.join(', ')}.`);
}
