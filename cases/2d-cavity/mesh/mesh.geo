// Two-dimensional unit-square lid-driven cavity.
//
// The default 65 nodes on each edge produce a uniform 64 x 64 grid split into
// first-order triangles. Reynolds number is set by a study YAML file, not by
// this geometry file.
// Override resolution with gmsh -setnumber nodes_per_edge 129, for example.

SetFactory("Built-in");

length = 1.0;
If (!Exists(nodes_per_edge))
  nodes_per_edge = 65;
EndIf

Point(1) = {-0.5 * length, -0.5 * length, 0.0};
Point(2) = { 0.5 * length, -0.5 * length, 0.0};
Point(3) = { 0.5 * length,  0.5 * length, 0.0};
Point(4) = {-0.5 * length,  0.5 * length, 0.0};

Line(1) = {1, 2}; // bottom
Line(2) = {2, 3}; // right
Line(3) = {3, 4}; // moving lid
Line(4) = {4, 1}; // left

Curve Loop(1) = {1, 2, 3, 4};
Plane Surface(1) = {1};

Transfinite Curve {1, 2, 3, 4} = nodes_per_edge;
Transfinite Surface {1};

Physical Curve("lid", 1) = {3};
Physical Curve("wall", 2) = {1, 2, 4};
Physical Surface("fluid", 3) = {1};

Mesh.ElementOrder = 1;
Mesh.MshFileVersion = 4.1;
Mesh.Binary = 0;
