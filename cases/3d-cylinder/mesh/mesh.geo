// Three-dimensional channel flow around a circular cylinder.
//
// The dimensions follow the familiar cylinder-wake benchmark proportions:
// a long rectangular channel with a spanwise cylinder close to the inlet.
// The cylinder passes through the full channel depth.

//                    y
//                    ^
//                    |
//   inlet       cylinder                              outlet
//     |            O                                     |
//     +--------------------------------------------------+ --> x
//
// Domain:   1.20 x 0.41 x 0.41
// Cylinder: radius 0.05, centre (0.20, 0.20), axis parallel to z

// Generate with:
//   gmsh -3 mesh.geo -o mesh.msh


SetFactory("OpenCASCADE");

length = 1.20;
height = 0.41;
depth = 0.41;

cylinder_x = 0.20;
cylinder_y = 0.20;
cylinder_radius = 0.05;

mesh_size_near = 0.0048;
mesh_size_wake = 0.0105;
mesh_size_far = 0.0200;
eps = 1.0e-6;

Box(1) = {0.0, 0.0, 0.0, length, height, depth};
Cylinder(2) = {
  cylinder_x, cylinder_y, 0.0,
  0.0, 0.0, depth,
  cylinder_radius
};

fluid[] = BooleanDifference{ Volume{1}; Delete; }{ Volume{2}; Delete; };

// Select boundaries geometrically so the physical groups stay readable even
// if OpenCASCADE changes the generated entity numbers.
inlet[] = Surface In BoundingBox {
  -eps, -eps, -eps,
   eps, height + eps, depth + eps
};
outlet[] = Surface In BoundingBox {
  length - eps, -eps, -eps,
  length + eps, height + eps, depth + eps
};
wall_y_min[] = Surface In BoundingBox {
  -eps, -eps, -eps,
  length + eps, eps, depth + eps
};
wall_y_max[] = Surface In BoundingBox {
  -eps, height - eps, -eps,
  length + eps, height + eps, depth + eps
};
wall_z_min[] = Surface In BoundingBox {
  -eps, -eps, -eps,
  length + eps, height + eps, eps
};
wall_z_max[] = Surface In BoundingBox {
  -eps, -eps, depth - eps,
  length + eps, height + eps, depth + eps
};
cylinder[] = Surface In BoundingBox {
  cylinder_x - cylinder_radius - eps,
  cylinder_y - cylinder_radius - eps,
  -eps,
  cylinder_x + cylinder_radius + eps,
  cylinder_y + cylinder_radius + eps,
  depth + eps
};

Physical Volume("fluid", 1) = {fluid[]};
Physical Surface("inlet", 2) = {inlet[]};
Physical Surface("outlet", 3) = {outlet[]};
Physical Surface("wall", 4) = {
  wall_y_min[], wall_y_max[], wall_z_min[], wall_z_max[]
};
Physical Surface("cylinder", 5) = {cylinder[]};

// Resolve the cylinder boundary and blend smoothly into the background mesh.
Field[1] = Distance;
Field[1].SurfacesList = {cylinder[]};
Field[1].Sampling = 100;

Field[2] = Threshold;
Field[2].InField = 1;
Field[2].SizeMin = mesh_size_near;
Field[2].SizeMax = mesh_size_far;
Field[2].DistMin = 0.012;
Field[2].DistMax = 0.12;

// Retain resolution through the near wake.
Field[3] = Box;
Field[3].VIn = mesh_size_wake;
Field[3].VOut = mesh_size_far;
Field[3].XMin = cylinder_x;
Field[3].XMax = 0.90;
Field[3].YMin = 0.075;
Field[3].YMax = 0.325;
Field[3].ZMin = 0.0;
Field[3].ZMax = depth;
Field[3].Thickness = 0.10;

Field[4] = Min;
Field[4].FieldsList = {2, 3};
Background Field = 4;

Mesh.MeshSizeExtendFromBoundary = 0;
Mesh.MeshSizeFromPoints = 0;
Mesh.MeshSizeFromCurvature = 0;
Mesh.Algorithm3D = 10; // HXT
Mesh.ElementOrder = 1;
Mesh.MshFileVersion = 4.1;
Mesh.Binary = 0;
