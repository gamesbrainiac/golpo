"""One-off seeding of golpo.board.md from every openspec/changes/*/tasks.md.

OVERWRITES the board, including task state. Use only before any task has been
claimed. The real, state-preserving sync is built by bootstrap-foundation group 6
(`make board-sync`); delete this file once that exists.

Usage: python3 tools/board/seed_board.py
"""
import re,sys,json,os,glob
import pathlib
REPO=pathlib.Path(__file__).resolve().parents[2]
ROOT=str(REPO/'openspec'/'changes')
PFX={'bootstrap-foundation':'FND','add-library':'LIB','add-playback':'PLY','add-plugin-runtime':'PLG','add-search-and-downloads':'SRD','add-reference-plugins':'REF','add-companion-texts':'TXT','add-open-distribution':'OPN'}
LINE=re.compile(r'^- \[( |x|X)\] (\d+)\.(\d+) (.*)$')
SUF=re.compile(r'^(.*?)\s*\(verify: (.*); model: (haiku|sonnet|opus); depends: ([^;()]*)\)\s*$')
def tid(ch,g,n): return f"{PFX[ch]}-{int(g)}{int(n):02d}"
def parse():
    tasks=[];errs=[]
    for ch in PFX:
        p=f'{ROOT}/{ch}/tasks.md'
        if not os.path.exists(p): continue
        group=None
        for i,l in enumerate(open(p),1):
            l=l.rstrip('\n')
            m=re.match(r'^## (\d+)\. (.*)$',l)
            if m: group=m.group(2); continue
            m=LINE.match(l)
            if not m:
                if l.startswith('- ['): errs.append(f'{ch}:{i} bad checkbox')
                continue
            s=SUF.match(m.group(4))
            if not s: errs.append(f'{ch}:{i} bad suffix: {l[-90:]}'); continue
            deps=[]
            for d in [x.strip() for x in s.group(4).split(',')]:
                if d in ('none',''): continue
                mm=re.match(r'^(?:([a-z-]+)/)?(\d+)\.(\d+)$',d)
                if not mm or (mm.group(1) and mm.group(1) not in PFX): errs.append(f'{ch}:{i} bad dep {d!r}'); continue
                deps.append(tid(mm.group(1) or ch,mm.group(2),mm.group(3)))
            tasks.append(dict(id=tid(ch,m.group(2),m.group(3)),change=ch,section=group,title=s.group(1).strip(),verify=s.group(2).strip(),model=s.group(3),deps=deps,done=m.group(1)!=' '))
    ids={t['id'] for t in tasks}
    for t in tasks:
        for d in t['deps']:
            if d not in ids: errs.append(f"{t['id']} unknown dep {d}")
    return tasks,errs

if __name__=='__main__':
    tasks,errs=parse()
    assert not errs, errs
    # Milestone M1: first human test on the Galaxy Tab S8 (core player) with the
    # plugin author docs fully verified. Everything these targets depend on is urgent.
    by={t['id']:t for t in tasks}
    targets=['PLY-603']+[t['id'] for t in tasks if t['id'].startswith('REF-7')]
    m1=set(); stack=list(targets)
    while stack:
        i=stack.pop()
        if i in m1: continue
        m1.add(i); stack+=by[i]['deps']
    PRI={'bootstrap-foundation':'urgent','add-library':'high','add-playback':'high','add-plugin-runtime':'high','add-search-and-downloads':'medium','add-reference-plugins':'medium','add-companion-texts':'medium','add-open-distribution':'medium'}
    out=["---","boardy: 1","title: Golpo","id_prefix: T","lease: 45m","columns:","  - { id: backlog, kind: backlog }","  - { id: ready, kind: ready }","  - { id: doing, kind: active, wip: 4 }","  - { id: review, kind: review }","  - { id: done, kind: done }","  - { id: cancelled, kind: cancelled }","x-source: openspec/changes/*/tasks.md","---","","# Golpo",""]
    # `make check` exists only once FND-208 lands; boardy ends an Acceptance list at the
    # first non-item line, so no blank line may follow the marker.
    def needs_check(i,seen=None):
        seen=seen or set()
        if i in seen: return False
        seen.add(i)
        return any(d=='FND-208' or needs_check(d,seen) for d in by[i]['deps'])
    cur=None;sec=None
    for t in tasks:
        if t['change']!=cur:
            cur=t['change']; sec=None; out+= [f"## {cur}",""]
        out.append(f"### {t['id']} {t['title']}")
        out.append(f"status: {'ready' if not t['deps'] else 'backlog'}")
        if t['deps']: out.append("depends: "+", ".join(t['deps']))
        out.append(f"group: {cur}")
        out.append(f"priority: {'urgent' if t['id'] in m1 else ('medium' if PRI[cur]=='urgent' else 'low')}")
        out.append(f"tags: model:{t['model']}, {'m1, ' if t['id'] in m1 else ''}{t['section'].lower().replace(',','')}")
        out+=["",f"OpenSpec: `openspec/changes/{cur}/tasks.md` task {t['id'].split('-')[1][:-2]}.{int(t['id'][-2:])}. Model tier: {t['model']}.","","Acceptance:",f"- [ ] {t['verify']}"]+(["- [ ] `make check` passes"] if needs_check(t['id']) else [])+[""]
    open(REPO/'golpo.board.md','w').write("\n".join(out))
    print(len(tasks),'tasks')
