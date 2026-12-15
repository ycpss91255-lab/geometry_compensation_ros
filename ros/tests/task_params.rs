use std::collections::HashMap;
use std::sync::Arc;

use geometry_compensation_core::mark_offset::{
    ColFeature, Feature, InstanceSelect, MarkSettings, OutputFrame, Roi, RowFeature, Scale,
    ScaleSource, Settings, Target,
};
use node_ros::rclrs::ParameterValue;
use node_ros::task::{from_params, TaskParams};

fn s(v: &str) -> ParameterValue {
    ParameterValue::String(Arc::from(v))
}

fn f(v: f64) -> ParameterValue {
    ParameterValue::Double(v)
}

fn i(v: i64) -> ParameterValue {
    ParameterValue::Integer(v)
}

fn b(v: bool) -> ParameterValue {
    ParameterValue::Bool(v)
}

fn ia(v: &[i64]) -> ParameterValue {
    ParameterValue::IntegerArray(Arc::from(v))
}

struct Params(HashMap<String, ParameterValue>);

impl Params {
    fn base() -> Self {
        let mut p = HashMap::new();
        for (key, value) in [
            ("mark_a.enabled", b(true)),
            ("mark_a.roi.x", ia(&[600, 900])),
            ("mark_a.roi.y", ia(&[300, 500])),
            ("mark_a.instance_select", s("union")),
            ("mark_a.min_extent_px", i(5)),
            ("mark_a.feature.row", s("bbox_center")),
            ("mark_a.feature.col", s("bbox_left")),
            ("mark_a.target.row_px", f(415.0)),
            ("mark_a.target.col_px", f(700.0)),
            ("mark_a.target.offset_x_opt_m", f(0.0)),
            ("mark_a.target.offset_y_opt_m", f(0.01)),
            ("mark_a.scale.source", s("known_height")),
            ("mark_a.scale.known_height_m", f(0.1)),
            ("mark_a.scale.known_width_m", f(0.2)),
            ("mark_a.scale.fixed_m_per_px", f(0.002)),
            ("mark_b.enabled", b(true)),
            ("mark_b.roi.x", ia(&[100, 400])),
            ("mark_b.roi.y", ia(&[500, 700])),
            ("mark_b.instance_select", s("largest")),
            ("mark_b.min_extent_px", i(3)),
            ("mark_b.feature.row", s("bbox_bottom")),
            ("mark_b.feature.col", s("centroid")),
            ("mark_b.target.row_px", f(650.0)),
            ("mark_b.target.col_px", f(250.0)),
            ("mark_b.target.offset_x_opt_m", f(-0.005)),
            ("mark_b.target.offset_y_opt_m", f(0.0)),
            ("mark_b.scale.source", s("mark_a")),
            ("mark_b.scale.known_height_m", f(0.05)),
            ("mark_b.scale.known_width_m", f(0.3)),
            ("mark_b.scale.fixed_m_per_px", f(0.004)),
            ("output_frame", s("body")),
            ("body_frame_id", s("synthetic_camera_link")),
        ] {
            p.insert(key.to_owned(), value);
        }
        Self(p)
    }

    fn set(mut self, key: &str, value: ParameterValue) -> Self {
        assert!(self.0.contains_key(key), "unknown key {key}");
        self.0.insert(key.to_owned(), value);
        self
    }

    fn without(mut self, key: &str) -> Self {
        assert!(self.0.remove(key).is_some(), "unknown key {key}");
        self
    }

    fn convert(&self) -> Result<TaskParams, String> {
        from_params(|key: &str| self.0.get(key).cloned()).map_err(|e| e.to_string())
    }

    fn ok(&self) -> TaskParams {
        match self.convert() {
            Ok(t) => t,
            Err(e) => panic!("expected Ok, got error: {e}"),
        }
    }

    fn err(&self) -> String {
        match self.convert() {
            Ok(t) => panic!("expected an error, got {:?}", t.settings),
            Err(e) => e,
        }
    }
}

fn assert_names(err: &str, key: &str) {
    assert!(err.contains(key), "error does not name {key}: {err}");
}

fn expected_settings() -> Settings {
    Settings {
        mark_a: MarkSettings {
            enabled: true,
            roi: Roi {
                x: 600..900,
                y: 300..500,
            },
            instance_select: InstanceSelect::Union,
            min_extent_px: 5,
            feature: Feature {
                row: RowFeature::BboxCenter,
                col: ColFeature::BboxLeft,
            },
            target: Target {
                row_px: 415.0,
                col_px: 700.0,
                offset_x_opt_m: 0.0,
                offset_y_opt_m: 0.01,
            },
            scale: Scale {
                source: ScaleSource::KnownHeight,
                known_height_m: Some(0.1),
                known_width_m: Some(0.2),
                fixed_m_per_px: Some(0.002),
            },
        },
        mark_b: MarkSettings {
            enabled: true,
            roi: Roi {
                x: 100..400,
                y: 500..700,
            },
            instance_select: InstanceSelect::Largest,
            min_extent_px: 3,
            feature: Feature {
                row: RowFeature::BboxBottom,
                col: ColFeature::Centroid,
            },
            target: Target {
                row_px: 650.0,
                col_px: 250.0,
                offset_x_opt_m: -0.005,
                offset_y_opt_m: 0.0,
            },
            scale: Scale {
                source: ScaleSource::MarkA,
                known_height_m: Some(0.05),
                known_width_m: Some(0.3),
                fixed_m_per_px: Some(0.004),
            },
        },
    }
}

#[test]
fn full_parameter_set_converts_to_core_settings() {
    let t = Params::base().ok();
    assert_eq!(t.settings, expected_settings());
    assert_eq!(t.output_frame, OutputFrame::Body);
    assert_eq!(t.body_frame_id, "synthetic_camera_link");
}

#[test]
fn output_frame_optical() {
    let t = Params::base().set("output_frame", s("optical")).ok();
    assert_eq!(t.output_frame, OutputFrame::Optical);
}

#[test]
fn every_scale_source_of_mark_a() {
    for (name, want) in [
        ("known_height", ScaleSource::KnownHeight),
        ("known_width", ScaleSource::KnownWidth),
        ("fixed", ScaleSource::Fixed),
    ] {
        let t = Params::base().set("mark_a.scale.source", s(name)).ok();
        assert_eq!(t.settings.mark_a.scale.source, want, "source {name}");
        assert_eq!(
            t.settings.mark_a.scale,
            Scale {
                source: want,
                ..expected_settings().mark_a.scale
            },
            "source {name}"
        );
    }
}

#[test]
fn every_scale_source_of_mark_b() {
    for (name, want) in [
        ("known_height", ScaleSource::KnownHeight),
        ("known_width", ScaleSource::KnownWidth),
        ("fixed", ScaleSource::Fixed),
        ("mark_a", ScaleSource::MarkA),
    ] {
        let t = Params::base().set("mark_b.scale.source", s(name)).ok();
        assert_eq!(t.settings.mark_b.scale.source, want, "source {name}");
    }
}

#[test]
fn every_instance_select() {
    for (name, want) in [
        ("union", InstanceSelect::Union),
        ("largest", InstanceSelect::Largest),
    ] {
        let t = Params::base().set("mark_a.instance_select", s(name)).ok();
        assert_eq!(t.settings.mark_a.instance_select, want, "{name}");
    }
}

#[test]
fn every_row_feature() {
    for (name, want) in [
        ("bbox_center", RowFeature::BboxCenter),
        ("bbox_top", RowFeature::BboxTop),
        ("bbox_bottom", RowFeature::BboxBottom),
        ("centroid", RowFeature::Centroid),
    ] {
        let t = Params::base().set("mark_a.feature.row", s(name)).ok();
        assert_eq!(t.settings.mark_a.feature.row, want, "{name}");
    }
}

#[test]
fn every_col_feature() {
    for (name, want) in [
        ("bbox_center", ColFeature::BboxCenter),
        ("bbox_left", ColFeature::BboxLeft),
        ("bbox_right", ColFeature::BboxRight),
        ("centroid", ColFeature::Centroid),
    ] {
        let t = Params::base().set("mark_a.feature.col", s(name)).ok();
        assert_eq!(t.settings.mark_a.feature.col, want, "{name}");
    }
}

#[test]
fn mark_b_disabled() {
    let t = Params::base().set("mark_b.enabled", b(false)).ok();
    assert!(!t.settings.mark_b.enabled);
    assert_eq!(t.settings.mark_a, expected_settings().mark_a);
}

#[test]
fn mark_b_disabled_is_not_validated() {
    let t = Params::base()
        .set("mark_b.enabled", b(false))
        .set("mark_b.roi.x", ia(&[100, 100]))
        .set("mark_b.scale.source", s("known_height"))
        .set("mark_b.scale.known_height_m", f(-1.0))
        .ok();
    assert!(!t.settings.mark_b.enabled);
}

#[test]
fn missing_key_names_the_key() {
    for key in Params::base().0.keys() {
        assert_names(&Params::base().without(key).err(), key);
    }
}

#[test]
fn disabled_mark_b_still_requires_all_keys() {
    for key in Params::base().0.keys() {
        if !key.starts_with("mark_b.") || key == "mark_b.enabled" {
            continue;
        }
        let err = Params::base()
            .set("mark_b.enabled", b(false))
            .without(key)
            .err();
        assert_names(&err, key);
    }
}

#[test]
fn wrong_type_names_the_key() {
    for (key, value) in [
        ("mark_a.enabled", s("yes")),
        ("mark_a.roi.y", f(1.0)),
        ("mark_a.min_extent_px", f(5.0)),
        ("mark_a.target.col_px", s("700")),
        ("mark_b.scale.known_width_m", b(true)),
        ("output_frame", i(0)),
    ] {
        assert_names(&Params::base().set(key, value).err(), key);
    }
}

#[test]
fn unknown_choice_names_the_key() {
    for (key, value) in [
        ("mark_a.instance_select", "biggest"),
        ("mark_a.feature.row", "bbox_left"),
        ("mark_a.feature.col", "bbox_top"),
        ("mark_a.scale.source", "depth"),
        ("mark_b.scale.source", "mark_b"),
        ("output_frame", "camera"),
    ] {
        assert_names(&Params::base().set(key, s(value)).err(), key);
    }
}

#[test]
fn bad_roi_names_the_key() {
    for (key, value) in [
        ("mark_a.roi.x", ia(&[600])),
        ("mark_a.roi.x", ia(&[600, 700, 800])),
        ("mark_a.roi.y", ia(&[-1, 500])),
        ("mark_b.roi.y", ia(&[500, 5_000_000_000])),
    ] {
        assert_names(&Params::base().set(key, value).err(), key);
    }
}

#[test]
fn empty_roi_names_the_mark_roi() {
    assert_names(
        &Params::base().set("mark_a.roi.x", ia(&[700, 700])).err(),
        "mark_a.roi",
    );
    assert_names(
        &Params::base().set("mark_b.roi.y", ia(&[600, 500])).err(),
        "mark_b.roi",
    );
}

#[test]
fn negative_min_extent_names_the_key() {
    assert_names(
        &Params::base().set("mark_a.min_extent_px", i(-1)).err(),
        "mark_a.min_extent_px",
    );
}

#[test]
fn empty_body_frame_id_names_the_key() {
    assert_names(
        &Params::base().set("body_frame_id", s("")).err(),
        "body_frame_id",
    );
}

#[test]
fn mark_a_disabled_names_the_key() {
    assert_names(
        &Params::base().set("mark_a.enabled", b(false)).err(),
        "mark_a.enabled",
    );
}

#[test]
fn mark_a_cannot_take_its_scale_from_mark_a() {
    assert_names(
        &Params::base().set("mark_a.scale.source", s("mark_a")).err(),
        "mark_a.scale.source",
    );
}

#[test]
fn used_scale_value_must_be_finite_and_positive() {
    for (source, key) in [
        ("known_height", "mark_a.scale.known_height_m"),
        ("known_width", "mark_a.scale.known_width_m"),
        ("fixed", "mark_a.scale.fixed_m_per_px"),
    ] {
        for bad in [0.0, -0.1, f64::NAN, f64::INFINITY] {
            let err = Params::base()
                .set("mark_a.scale.source", s(source))
                .set(key, f(bad))
                .err();
            assert_names(&err, key);
        }
    }
}

#[test]
fn unused_scale_value_is_not_checked() {
    let t = Params::base()
        .set("mark_a.scale.source", s("fixed"))
        .set("mark_a.scale.known_height_m", f(0.0))
        .set("mark_a.scale.known_width_m", f(-1.0))
        .ok();
    assert_eq!(t.settings.mark_a.scale.source, ScaleSource::Fixed);
}

#[test]
fn target_must_be_finite() {
    for key in [
        "mark_b.target.row_px",
        "mark_b.target.col_px",
        "mark_b.target.offset_x_opt_m",
        "mark_b.target.offset_y_opt_m",
    ] {
        assert_names(&Params::base().set(key, f(f64::NAN)).err(), key);
    }
}

#[test]
fn integer_value_for_a_float_key_converts_to_float() {
    let t = Params::base()
        .set("mark_a.target.row_px", i(415))
        .set("mark_a.target.col_px", i(700))
        .set("mark_a.target.offset_x_opt_m", i(0))
        .set("mark_a.target.offset_y_opt_m", i(-1))
        .set("mark_a.scale.known_height_m", i(2))
        .set("mark_a.scale.known_width_m", i(3))
        .set("mark_a.scale.fixed_m_per_px", i(1))
        .set("mark_b.target.row_px", i(650))
        .set("mark_b.target.col_px", i(250))
        .set("mark_b.target.offset_x_opt_m", i(1))
        .set("mark_b.target.offset_y_opt_m", i(0))
        .set("mark_b.scale.known_height_m", i(4))
        .set("mark_b.scale.known_width_m", i(5))
        .set("mark_b.scale.fixed_m_per_px", i(6))
        .ok();
    assert_eq!(
        t.settings.mark_a.target,
        Target {
            row_px: 415.0,
            col_px: 700.0,
            offset_x_opt_m: 0.0,
            offset_y_opt_m: -1.0,
        }
    );
    assert_eq!(
        t.settings.mark_a.scale,
        Scale {
            source: ScaleSource::KnownHeight,
            known_height_m: Some(2.0),
            known_width_m: Some(3.0),
            fixed_m_per_px: Some(1.0),
        }
    );
    assert_eq!(
        t.settings.mark_b.target,
        Target {
            row_px: 650.0,
            col_px: 250.0,
            offset_x_opt_m: 1.0,
            offset_y_opt_m: 0.0,
        }
    );
    assert_eq!(
        t.settings.mark_b.scale,
        Scale {
            source: ScaleSource::MarkA,
            known_height_m: Some(4.0),
            known_width_m: Some(5.0),
            fixed_m_per_px: Some(6.0),
        }
    );
}

#[test]
fn integer_value_for_the_used_scale_is_validated_as_float() {
    for (source, key) in [
        ("known_height", "mark_a.scale.known_height_m"),
        ("known_width", "mark_a.scale.known_width_m"),
        ("fixed", "mark_a.scale.fixed_m_per_px"),
    ] {
        for bad in [0, -1] {
            let err = Params::base()
                .set("mark_a.scale.source", s(source))
                .set(key, i(bad))
                .err();
            assert_names(&err, key);
        }
    }
}

#[test]
fn non_number_for_a_float_key_names_the_key() {
    for key in [
        "mark_a.target.row_px",
        "mark_a.target.col_px",
        "mark_a.target.offset_x_opt_m",
        "mark_a.target.offset_y_opt_m",
        "mark_a.scale.known_height_m",
        "mark_a.scale.known_width_m",
        "mark_a.scale.fixed_m_per_px",
        "mark_b.target.row_px",
        "mark_b.target.offset_y_opt_m",
        "mark_b.scale.fixed_m_per_px",
    ] {
        for value in [
            s("1"),
            b(true),
            ia(&[1]),
            ParameterValue::DoubleArray(Arc::from([1.0])),
        ] {
            assert_names(&Params::base().set(key, value).err(), key);
        }
    }
}
