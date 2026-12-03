// SPDX-License-Identifier: AGPL-3.0-or-later
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef void* PBMesh;
typedef double (*PBSDF)(double, double, double, void*);
typedef int (*PBCancel)(void*);
PBMesh pb_mesh(const double* triangles, int triangleCount);
PBMesh pb_simplify(PBMesh mesh,double tolerance);
void pb_free(PBMesh mesh);
const char* pb_error(void);
int pb_triangle_count(PBMesh mesh);
double pb_volume(PBMesh mesh);
int pb_triangles(PBMesh mesh, double* values, int capacity);
PBMesh pb_boolean(PBMesh a, PBMesh b, int operation);
PBMesh pb_split(PBMesh a, PBMesh b, PBMesh* outside);
PBMesh pb_union(PBMesh const* meshes, int count);
PBMesh pb_plane(PBMesh mesh, double nx, double ny, double nz, double offset, int positive);
int pb_part_count(PBMesh mesh);
int pb_parts(PBMesh mesh,PBMesh* parts,int capacity);
PBMesh pb_part(PBMesh mesh, int index);
PBMesh pb_levelset(PBSDF sdf, void* context, const double* bounds, double step, PBCancel cancel);
PBMesh pb_extrude(const double* xy, const int* sizes, int paths, double depth);
int pb_triangulate(const double* xy,const int* sizes,int paths,int* indices,int capacity);
#ifdef __cplusplus
}
#endif
