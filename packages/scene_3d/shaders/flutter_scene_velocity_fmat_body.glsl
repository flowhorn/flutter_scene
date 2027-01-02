// Shared body for a `.fmat`'s generated velocity vertex variant.
//
// Requires VertexInputs and Vertex() to be declared first by including
// material_vertex.glsl (the generated variant defines HAS_MATERIAL_VERTEX and
// supplies its own Vertex()), and SelectVelocityMaterialParams(), which the
// generated variant declares. The author's hook runs twice, once with this
// frame's material parameters, model transform and camera position and once
// with the last frame's, so what it adds to a vertex's motion reaches the
// motion vectors.
//
// FLUTTER_SCENE_SKINNED_VELOCITY selects the variant for skinned meshes, which
// poses the vertex with each frame's joints before the hook runs.

uniform VelocityFrameInfo {
  mat4 current_view_projection;
  mat4 previous_view_projection;
  vec4 current_previous_jitter; // xy: current jitter NDC, zw: previous jitter NDC
  vec4 camera_position;         // xyz: world-space eye
  // xyz: normalized world-space forward. w: 1 to draw only where linear_depth
  // holds this surface.
  vec4 camera_forward;
} frame_info;

// What the last frame drew this item with.
uniform VelocityMaterialInfo {
  mat4 previous_model_transform;
  vec4 previous_camera_position; // xyz: world-space eye
} material_info;

#include <normal_transform.glsl>

in vec3 position;
in vec3 normal;
in vec2 texture_coords;
in vec2 texture_coords_1;
in vec4 color;
in vec4 tangent;

#ifdef FLUTTER_SCENE_SKINNED_VELOCITY
in vec4 joints;
in vec4 weights;
#else
// The color variant's instance record, so both draw with one vertex layout
// and neither takes more attribute slots than the other.
in vec4 model_transform_0;
in vec4 model_transform_1;
in vec4 model_transform_2;
in vec4 model_transform_3;
in vec4 instance_color;
#endif

#ifdef FLUTTER_SCENE_SKINNED_VELOCITY
uniform VelocitySkinnedModelInfo {
  float current_joint_texture_size;
  float previous_joint_texture_size;
  float enable_skinning;
  float padding;
} model_info;

#include <flutter_scene_joint_palette.glsl>

#ifdef FLUTTER_SCENE_JOINT_PALETTE
uniform JointPalette {
  vec4 rows[3 * FLUTTER_SCENE_JOINT_PALETTE_CAPACITY];
}
joint_palette;
uniform PreviousJointPalette {
  vec4 rows[3 * FLUTTER_SCENE_JOINT_PALETTE_CAPACITY];
}
previous_joint_palette;
#else
uniform sampler2D current_joints_texture;
uniform sampler2D previous_joints_texture;

mat4 SkinMatrixFrom(sampler2D joints_texture, float size, vec4 w) {
  return JointFromTexture(joints_texture, size, joints.x) * w.x +
         JointFromTexture(joints_texture, size, joints.y) * w.y +
         JointFromTexture(joints_texture, size, joints.z) * w.z +
         JointFromTexture(joints_texture, size, joints.w) * w.w;
}
#endif

// Builds the same VertexInputs the color pass hands to Vertex(). The joints
// already place the vertices in the world, so the model transform the hook
// sees is the identity.
VertexInputs FlutterSceneVelocityVertexInputs(
    mat4 skin_matrix, vec3 camera_position) {
  mat4 model_transform = skin_matrix;
#else
// Builds the same VertexInputs the color pass hands to Vertex().
VertexInputs FlutterSceneVelocityVertexInputs(
    mat4 model_transform, vec3 camera_position) {
#endif
  vec4 model_position = model_transform * vec4(position, 1.0);
  VertexInputs vertex;
  vertex.position = position;
  vertex.normal = normal;
  vertex.tangent = tangent;
  vertex.world_position = model_position.xyz;
  vertex.world_normal = WorldNormalMatrix(mat3(model_transform)) * normal;
  vec3 world_tangent = mat3(model_transform) * tangent.xyz;
  float tangent_length_squared = dot(world_tangent, world_tangent);
  float tangent_sign = determinant(mat3(model_transform)) < 0.0
      ? -tangent.w : tangent.w;
  vertex.world_tangent = tangent_length_squared > 1e-10
      ? vec4(world_tangent * inversesqrt(tangent_length_squared), tangent_sign)
      : vec4(0.0);
  vertex.uv = texture_coords;
  vertex.uv1 = texture_coords_1;
  vertex.camera_position = camera_position;
#ifdef FLUTTER_SCENE_SKINNED_VELOCITY
  vertex.position = model_position.xyz;
  vertex.normal = mat3(model_transform) * normal;
  vertex.tangent = vec4(mat3(model_transform) * tangent.xyz, tangent.w);
  vertex.color = color;
  vertex.model_transform = mat4(1.0);
#else
  vertex.color = color * instance_color;
  vertex.model_transform = model_transform;
#endif
  return vertex;
}

void main() {
#ifdef FLUTTER_SCENE_SKINNED_VELOCITY
  vec4 w = NormalizedSkinWeights(weights);
#ifdef FLUTTER_SCENE_JOINT_PALETTE
  uvec4 joint_rows = JointRowIndices(joints);
  mat4 cur_model =
      FLUTTER_SCENE_PALETTE_SKIN_MATRIX(joint_palette, joint_rows, w);
  mat4 prev_model = FLUTTER_SCENE_PALETTE_SKIN_MATRIX(previous_joint_palette,
                                                      joint_rows, w);
#else
  mat4 cur_model = SkinMatrixFrom(
      current_joints_texture, model_info.current_joint_texture_size, w);
  mat4 prev_model = SkinMatrixFrom(
      previous_joints_texture, model_info.previous_joint_texture_size, w);
#endif
#else
  mat4 cur_model = mat4(model_transform_0, model_transform_1,
                        model_transform_2, model_transform_3);
  mat4 prev_model = material_info.previous_model_transform;
#endif

  VertexInputs cur = FlutterSceneVelocityVertexInputs(
      cur_model, frame_info.camera_position.xyz);
  VertexInputs prev = FlutterSceneVelocityVertexInputs(
      prev_model, material_info.previous_camera_position.xyz);
  SelectVelocityMaterialParams(false);
  Vertex(cur);
  SelectVelocityMaterialParams(true);
  Vertex(prev);

  vec4 cur_world = vec4(cur.world_position, 1.0);
  vec4 prev_world = vec4(prev.world_position, 1.0);
  v_current_clip = frame_info.current_view_projection * cur_world;
  v_previous_clip = frame_info.previous_view_projection * prev_world;
  v_static_clip = frame_info.previous_view_projection * cur_world;

  v_view_depth = dot(cur_world.xyz - frame_info.camera_position.xyz,
                     frame_info.camera_forward.xyz);
  gl_Position = v_current_clip;

  // Keep every declared mesh input and the last frame's block live, so a hook
  // that fully replaces world_position cannot strip them from reflection.
  gl_Position += vertex_keep_alive.keep_alive.x *
      vec4(position + normal + vec3(texture_coords + texture_coords_1, 0.0) +
               color.xyz + tangent.xyz +
#ifdef FLUTTER_SCENE_SKINNED_VELOCITY
               joints.xyz + weights.xyz +
               vec3(model_info.enable_skinning) +
#else
               instance_color.xyz +
               model_transform_0.xyz + model_transform_1.xyz +
               model_transform_2.xyz + model_transform_3.xyz +
#endif
               material_info.previous_model_transform[3].xyz +
               material_info.previous_camera_position.xyz,
           0.0);
#ifdef MATERIAL_PARAMS_KEEP_ALIVE
  gl_Position.x += vertex_keep_alive.keep_alive.x * MATERIAL_PARAMS_KEEP_ALIVE;
#endif
#ifdef MATERIAL_ATTRIBUTES_KEEP_ALIVE
  gl_Position.x +=
      vertex_keep_alive.keep_alive.x * MATERIAL_ATTRIBUTES_KEEP_ALIVE;
#endif
}
