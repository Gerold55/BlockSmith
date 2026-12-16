#!/usr/bin/env python3
# BlockSmith v28: the project's own site (blocksmithvoxel.org and its subdomains) is an approved online-content site for everyone.
# Run from the repo root with the game closed; keeps source/RemoteContent.cpp.bak_v28; safe to run twice. Then rebuild.
import os, shutil, sys
p = 'source/RemoteContent.cpp'
if not os.path.exists(p): sys.exit('Run this from the repo root (the folder with source/).')
raw = open(p, 'rb').read(); crlf = b'\r\n' in raw
t = raw.decode('utf-8').replace('\r\n', '\n')
if 'blocksmithvoxel.org' in t: sys.exit('Already patched.')
k = '    for (const auto& d : policy.extraDomains) {\n'
if t.count(k) != 1: sys.exit('Could not find the spot in hostAllowed (the file differs from expected); nothing changed.')
add = ('    // The project\'s own site (the Online content list and its pictures): approved for everyone, so players don\'t have to list it.\n'
       '    // A mod still has to declare it in remote_sources, and only https:// addresses are ever fetched.\n'
       '    if (host == "blocksmithvoxel.org" || endsWith(host, ".blocksmithvoxel.org")) return true;\n')
shutil.copyfile(p, p + '.bak_v28')
t = t.replace(k, add + k, 1)
open(p, 'wb').write((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))
print('patched', p, '- rebuild now. (No rebuild? Add  remote_domains = blocksmithvoxel.org  to settings.txt instead.)')
