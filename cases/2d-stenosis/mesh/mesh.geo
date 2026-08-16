// Two-dimensional channel with a smooth one-sided cosine stenosis.

SetFactory("Built-in");

length = 0.04;
height = 0.005;
stenosis_start = 0.005;
stenosis_length = 0.01;
stenosis_height = 0.0025;
stenosis_segments = 80;
mesh_size = 0.00035;
stenosis_dx = stenosis_length / stenosis_segments;

Point(1) = {0.0, 0.0, 0.0, mesh_size};

For i In {0:stenosis_segments}
  x = stenosis_start + i * stenosis_dx;
  y = 0.5 * stenosis_height
      * (1.0 - Cos(2.0 * Pi * (x - stenosis_start) / stenosis_length));
  Point(2 + i) = {x, y, 0.0, mesh_size};
EndFor

downstream = 3 + stenosis_segments;
outlet_top = downstream + 1;
inlet_top = outlet_top + 1;

Point(downstream) = {length, 0.0, 0.0, mesh_size};
Point(outlet_top) = {length, height, 0.0, mesh_size};
Point(inlet_top) = {0.0, height, 0.0, mesh_size};

Line(1) = {1, inlet_top};
Line(2) = {inlet_top, outlet_top};
Line(3) = {outlet_top, downstream};
Line(4) = {2 + stenosis_segments, downstream};
Spline(5) = {2:2 + stenosis_segments};
Line(6) = {1, 2};

Curve Loop(7) = {1, 2, 3, -4, -5, -6};
Plane Surface(8) = {7};

Physical Surface("fluid", 3) = {8};
Physical Curve("inlet", 4) = {1};
Physical Curve("outlet", 5) = {3};
Physical Curve("wall", 6) = {2, 4, 5, 6};

Mesh.ElementOrder = 1;
Mesh.MshFileVersion = 4.1;
Mesh.Binary = 0;
