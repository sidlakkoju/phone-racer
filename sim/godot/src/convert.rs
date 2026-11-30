use glam::{DMat3, DQuat, DVec3};
use godot::prelude::*;

pub fn dvec(v: Vector3) -> DVec3 {
    DVec3::new(v.x as f64, v.y as f64, v.z as f64)
}

pub fn vec3(v: DVec3) -> Vector3 {
    Vector3::new(v.x as f32, v.y as f32, v.z as f32)
}

pub fn dquat_from_basis(b: &Basis) -> DQuat {
    let x = dvec(b.col_a());
    let y = dvec(b.col_b());
    let z = dvec(b.col_c());
    DQuat::from_mat3(&DMat3::from_cols(x, y, z)).normalize()
}

pub fn basis_from_dquat(q: DQuat) -> Basis {
    let m = DMat3::from_quat(q);
    Basis::from_cols(vec3(m.x_axis), vec3(m.y_axis), vec3(m.z_axis))
}
