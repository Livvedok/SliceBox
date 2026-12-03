#!/usr/bin/env python3
"""Independent binary-STL edge/fan audit; no mesh packages or app code imported."""
import argparse,collections,json,math,pathlib,struct

def check(path):
    raw=path.read_bytes();assert len(raw)>=84
    count=struct.unpack_from('<I',raw,80)[0];assert len(raw)==84+count*50
    edges=collections.defaultdict(list);directions=collections.Counter();incident=collections.defaultdict(set)
    vertices={};faces=set();degenerate=duplicate=0
    for i in range(count):
        values=struct.unpack_from('<12fH',raw,84+i*50)[3:12]
        assert all(math.isfinite(v) for v in values),str(path)
        points=[tuple(values[j:j+3]) for j in (0,3,6)]
        ids=[]
        for p in points:
            key=tuple(round(v*10000) for v in p)
            ids.append(vertices.setdefault(key,len(vertices)))
            incident[ids[-1]].add(i)
        a,b,c=points;u=[b[k]-a[k] for k in range(3)];v=[c[k]-a[k] for k in range(3)]
        cross=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]
        if len(set(ids))<3 or sum(x*x for x in cross)<4e-20:degenerate+=1
        face=tuple(sorted(ids))
        if face in faces:duplicate+=1
        faces.add(face)
        for a,b in zip(ids,ids[1:]+ids[:1]):
            edge=tuple(sorted((a,b)));edges[edge].append(i);directions[edge]+=1 if a<b else -1
    adjacency=collections.defaultdict(set)
    for items in edges.values():
        if len(items)==2:
            a,b=items;adjacency[a].add(b);adjacency[b].add(a)
    bad_vertices=0
    for items in incident.values():
        remaining=set(items);stack=[remaining.pop()]
        while stack:
            neighbors=adjacency[stack.pop()] & remaining;remaining-=neighbors;stack.extend(neighbors)
        bad_vertices+=bool(remaining)
    result={'file':path.name,'triangles':count,'boundaryEdges':sum(len(v)==1 for v in edges.values()),
            'nonManifoldEdges':sum(len(v)>2 for v in edges.values()),
            'inconsistentEdges':sum(len(v)==2 and directions[e]!=0 for e,v in edges.items()),
            'nonManifoldVertices':bad_vertices,'degenerateFaces':degenerate,'duplicateFaces':duplicate}
    assert count>0 and not any(result[k] for k in result if k not in ('file','triangles')),result
    return result

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('folder',type=pathlib.Path);p.add_argument('--output',type=pathlib.Path,required=True);a=p.parse_args()
    manifest=json.loads((a.folder/'report.json').read_text())
    results=[check(a.folder/r['file']) for r in manifest['results']]
    assert results
    a.output.write_text(json.dumps({'method':'Independent standard-library STL directed-edge and vertex-fan audit at 0.0001 mm weld precision','cases':manifest['casesCompleted'],'objects':len(results),'passed':True,'results':results},indent=2)+'\n')
    print(f'PASS: {manifest["casesCompleted"]} editing cases, {len(results)} exported objects; zero open/non-manifold/inconsistent edges, bow-tie vertices, duplicate or degenerate faces.')
if __name__=='__main__':main()
