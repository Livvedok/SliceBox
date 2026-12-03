// SPDX-License-Identifier: AGPL-3.0-or-later
#include "PrintboxMesh.h"
#include <manifold/manifold.h>
#include <manifold/cross_section.h>
#include <manifold/polygon.h>
#include <stdexcept>
#include <string>
#include <memory>
#include <map>
#include <set>
#include <array>
#include <numeric>
#include <cmath>
using namespace manifold;
static thread_local std::string error;
static PBMesh result(Manifold m) {
  if (m.Status() != Manifold::Error::NoError) throw std::runtime_error("Mesh must be closed, consistently wound and manifold (kernel status " + std::to_string(int(m.Status())) + ").");
  m=m.Simplify(0.0002);
  if (m.Status() != Manifold::Error::NoError) throw std::runtime_error("Mesh simplification failed.");
  return new Manifold(std::move(m));
}
#define TRY try { error.clear();
#define CATCH } catch (const std::exception& e) { error=e.what(); return nullptr; } catch (...) { error="Mesh operation failed."; return nullptr; }
PBMesh pb_mesh(const double* t, int count) { TRY
  MeshGL64 mesh; mesh.numProp=3;
  mesh.vertProperties.assign(t,t+size_t(count)*9);
  for (int i=0;i<count*3;i++) mesh.triVerts.push_back(i);
  mesh.Merge(); return result(Manifold(mesh));
CATCH }
void pb_free(PBMesh mesh) { delete static_cast<Manifold*>(mesh); }
PBMesh pb_simplify(PBMesh mesh,double tolerance) { TRY
  if (!std::isfinite(tolerance) || tolerance<=0) throw std::runtime_error("Invalid simplification tolerance.");
  return result(static_cast<Manifold*>(mesh)->Simplify(tolerance));
CATCH }
const char* pb_error() { return error.c_str(); }
int pb_triangle_count(PBMesh mesh) { return int(static_cast<Manifold*>(mesh)->NumTri()); }
double pb_volume(PBMesh mesh) { return static_cast<Manifold*>(mesh)->Volume(); }
// STL drops indexed vertex identity. A valid indexed manifold may contain
// coincident vertices belonging to separate fans (common in scanned meshes).
// Separate only those collisions, within 0.8 micrometers, before triangle-soup
// export. Keep the dominant incident plane and reject flips/degenerate faces.
static std::vector<vec3> exportVertices(const MeshGL64& m) {
  const size_t count=m.NumVert();
  std::vector<size_t> parent(count);std::iota(parent.begin(),parent.end(),0);
  auto root=[&](size_t i){while(parent[i]!=i)i=parent[i];return i;};
  for(size_t i=0;i<m.mergeFromVert.size();++i)parent[root(m.mergeFromVert[i])]=root(m.mergeToVert[i]);
  std::vector<vec3> points(count);
  for(size_t i=0;i<count;++i){parent[i]=root(i);points[i]=vec3(m.vertProperties[i*m.numProp],m.vertProperties[i*m.numProp+1],m.vertProperties[i*m.numProp+2]);}
  using Key=std::array<int64_t,3>;
  auto key=[](vec3 p,bool f){Key k;for(int j=0;j<3;++j)k[j]=std::llround((f?double(float(p[j])):p[j])*10000.0);return k;};
  std::map<Key,size_t> occupied,rounded;
  std::vector<bool> collision(count,false);size_t collisions=0;
  for(size_t v=0;v<count;++v)if(parent[v]==v){
    bool a=occupied.emplace(key(points[v],false),v).second,b=rounded.emplace(key(points[v],true),v).second;
    if(!a || !b){collision[v]=true;++collisions;}
  }
  if(collisions==0)return points;
  std::vector<vec3> sum(count,vec3(0.0)),plane(count,vec3(0.0));
  std::vector<double> area(count,0);
  std::vector<std::vector<size_t>> incident(count);
  for(size_t i=0;i<m.triVerts.size();i+=3){
    size_t a=parent[m.triVerts[i]],b=parent[m.triVerts[i+1]],c=parent[m.triVerts[i+2]];
    vec3 n=la::cross(points[b]-points[a],points[c]-points[a]);double ar=la::length(n);
    for(auto v:{a,b,c})if(collision[v]){incident[v].push_back(i);sum[v]+=points[a]+points[b]+points[c]-points[v]*3.0;if(ar>area[v]){area[v]=ar;plane[v]=n/ar;}}
  }
  auto fits=[&](size_t v,vec3 p){
    if(occupied.count(key(p,false)) || rounded.count(key(p,true)))return false;
    for(auto t:incident[v]){
      vec3 old[3],next[3];
      for(int j=0;j<3;++j){size_t id=parent[m.triVerts[t+j]];old[j]=points[id];next[j]=id==v?p:old[j];}
      vec3 n=la::cross(old[1]-old[0],old[2]-old[0]),nn=la::cross(next[1]-next[0],next[2]-next[0]);
      if(la::length(nn)<2e-10 || la::dot(n,nn)<=0)return false;
    }
    return true;
  };
  for(size_t v=0;v<count;++v)if(collision[v]){
    vec3 original=points[v];
    if(occupied.count(key(original,false)) || rounded.count(key(original,true))){
      std::vector<vec3> directions={sum[v]};
      for(auto t:incident[v])for(int j=0;j<3;++j){size_t neighbor=parent[m.triVerts[t+j]];if(neighbor!=v)directions.push_back(points[neighbor]-original);}
      for(int x=-1;x<=1;++x)for(int y=-1;y<=1;++y)for(int z=-1;z<=1;++z)if(x||y||z)directions.push_back(vec3(x,y,z));
      bool found=false;
      for(int planar:{1,0}){
      for(double distance:{0.00011,0.00016,0.00024,0.00032,0.00064,0.0008}){
        for(vec3 d:directions){
          if(planar)d-=plane[v]*la::dot(d,plane[v]);double len=la::length(d);if(len<1e-15)continue;d/=len;
          for(double sign:{1.0,-1.0}){vec3 p=original+d*(distance*sign);if(fits(v,p)){points[v]=p;found=true;break;}}
          if(found)break;
        }
        if(found)break;
      }
      if(found)break;
      }
      if(!found)throw std::runtime_error("Cannot separate coincident vertex fans at STL precision without changing a face. Original preserved.");
    }
    occupied[key(points[v],false)]=v;rounded[key(points[v],true)]=v;
  }
  for(size_t i=0;i<count;++i)points[i]=points[parent[i]];
  return points;
}
int pb_triangles(PBMesh mesh,double* values,int capacity) { try {
  auto m=static_cast<Manifold*>(mesh)->GetMeshGL64();
  if (size_t(capacity)<m.triVerts.size()*3) return 0;
  auto points=exportVertices(m);
  size_t out=0; for(auto i:m.triVerts) for(int k=0;k<3;k++) values[out++]=points[i][k];
  return int(out);
} catch(const std::exception& e){error=e.what();return 0;} }
PBMesh pb_boolean(PBMesh a,PBMesh b,int operation) { TRY
  return result(static_cast<Manifold*>(a)->Boolean(*static_cast<Manifold*>(b), operation==0?OpType::Add:operation==1?OpType::Subtract:OpType::Intersect));
CATCH }
PBMesh pb_split(PBMesh a,PBMesh b,PBMesh* outside) { TRY
  *outside=nullptr;
  auto halves=static_cast<Manifold*>(a)->Split(*static_cast<Manifold*>(b));
  // Color boundaries no longer need ancestor face IDs. Resetting provenance
  // lets Simplify collapse the coplanar slivers left at multi-color junctions.
  std::unique_ptr<Manifold> inside(static_cast<Manifold*>(result(halves.first.AsOriginal())));
  std::unique_ptr<Manifold> rest(static_cast<Manifold*>(result(halves.second.AsOriginal())));
  *outside=rest.release();
  return inside.release();
CATCH }
PBMesh pb_union(PBMesh const* meshes,int count) { TRY
  std::vector<Manifold> values;values.reserve(count);
  for(int i=0;i<count;i++) values.push_back(*static_cast<Manifold*>(meshes[i]));
  return result(Manifold::BatchBoolean(values,OpType::Add));
CATCH }
PBMesh pb_plane(PBMesh m,double x,double y,double z,double offset,int positive) { TRY
  vec3 n(x,y,z); if(!positive){n=-n;offset=-offset;} return result(static_cast<Manifold*>(m)->TrimByPlane(n,offset));
CATCH }
int pb_part_count(PBMesh m) { return int(static_cast<Manifold*>(m)->Decompose().size()); }
int pb_parts(PBMesh m,PBMesh* output,int capacity) { try {
  auto parts=static_cast<Manifold*>(m)->Decompose();
  if(capacity<int(parts.size()))throw std::runtime_error("Insufficient component capacity.");
  std::vector<std::unique_ptr<Manifold>> handles;handles.reserve(parts.size());
  for(auto& part:parts)handles.emplace_back(static_cast<Manifold*>(result(std::move(part))));
  for(size_t i=0;i<handles.size();++i)output[i]=handles[i].release();
  return int(handles.size());
}catch(const std::exception& e){error=e.what();return -1;} }
PBMesh pb_part(PBMesh m,int index) { TRY
  auto parts=static_cast<Manifold*>(m)->Decompose();
  if(index<0 || size_t(index)>=parts.size()) throw std::runtime_error("Invalid part index.");
  return result(std::move(parts[index]));
CATCH }
PBMesh pb_levelset(PBSDF sdf,void* context,const double* b,double step,PBCancel cancel) { TRY
  auto fn=[=](vec3 p){ if(cancel && cancel(context)) throw std::runtime_error("Cancelled");return sdf(p.x,p.y,p.z,context);};
  return result(Manifold::LevelSet(fn,Box(vec3(b[0],b[1],b[2]),vec3(b[3],b[4],b[5])),step,0,-1,false));
CATCH }
PBMesh pb_extrude(const double* xy,const int* sizes,int paths,double depth) { TRY
  Polygons polygons;size_t i=0;
  for(int p=0;p<paths;p++){SimplePolygon polygon;for(int j=0;j<sizes[p];j++){polygon.push_back(vec2(xy[i],xy[i+1]));i+=2;}polygons.push_back(std::move(polygon));}
  return result(Manifold::Extrude(CrossSection(polygons,CrossSection::FillRule::NonZero).ToPolygons(),depth));
CATCH }
int pb_triangulate(const double* xy,const int* sizes,int paths,int* indices,int capacity) {try {
  error.clear();Polygons polygons;size_t i=0;
  for(int p=0;p<paths;++p){SimplePolygon polygon;for(int j=0;j<sizes[p];++j){polygon.emplace_back(xy[i],xy[i+1]);i+=2;}polygons.push_back(std::move(polygon));}
  auto triangles=Triangulate(polygons,1e-9,false);
  if(triangles.size()*3>size_t(capacity))throw std::runtime_error("Insufficient hole triangulation capacity.");
  int n=0;for(auto t:triangles)for(int j=0;j<3;++j)indices[n++]=t[j];return n;
}catch(const std::exception& e){error=e.what();return -1;}}
