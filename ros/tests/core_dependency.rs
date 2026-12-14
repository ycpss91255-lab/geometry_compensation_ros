use geometry_compensation_core::mark_offset::{
    compute, ColFeature, Feature, InstanceSelect, MarkSettings, Mask, OutputFrame, Roi, RowFeature,
    Scale, ScaleSource, Settings, Status, Target,
};

#[test]
fn computes_optical_offset_from_synthetic_mask() {
    let mask = Mask::new(3, 3, vec![1; 9]).unwrap();
    let mark_a = MarkSettings {
        enabled: true,
        roi: Roi { x: 0..3, y: 0..3 },
        instance_select: InstanceSelect::Union,
        min_extent_px: 1,
        feature: Feature {
            row: RowFeature::BboxCenter,
            col: ColFeature::BboxCenter,
        },
        target: Target {
            row_px: 2.0,
            col_px: 0.0,
            offset_x_opt_m: 0.0,
            offset_y_opt_m: 0.0,
        },
        scale: Scale {
            source: ScaleSource::Fixed,
            known_height_m: None,
            known_width_m: None,
            fixed_m_per_px: Some(0.25),
        },
    };
    let settings = Settings {
        mark_b: MarkSettings {
            enabled: false,
            ..mark_a.clone()
        },
        mark_a,
    };

    let result = compute(&settings, OutputFrame::Optical, &[mask], None).unwrap();

    assert_eq!(result.status, Status::Ok);
    assert_eq!(result.marks[0].dx, 0.25);
    assert_eq!(result.marks[0].dy, -0.25);
}
