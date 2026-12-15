use std::fmt;
use std::ops::Range;

use geometry_compensation_core::mark_offset::{
    ColFeature, ConfigError, Feature, InstanceSelect, MarkSettings, OutputFrame, Roi, RowFeature,
    Scale, ScaleSource, Settings, Target,
};
use rclrs::ParameterValue;

#[derive(Debug, Clone, PartialEq)]
pub struct TaskParams {
    pub settings: Settings,
    pub output_frame: OutputFrame,
    pub body_frame_id: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum TaskError {
    Param { key: String, reason: String },
    Config(ConfigError),
}

impl fmt::Display for TaskError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            TaskError::Param { key, reason } => write!(f, "parameter '{key}': {reason}"),
            TaskError::Config(e) => e.fmt(f),
        }
    }
}

impl std::error::Error for TaskError {}

impl From<ConfigError> for TaskError {
    fn from(e: ConfigError) -> Self {
        TaskError::Config(e)
    }
}

struct Reader<F> {
    lookup: F,
}

impl<F: FnMut(&str) -> Option<ParameterValue>> Reader<F> {
    fn get(&mut self, key: &str) -> Result<ParameterValue, TaskError> {
        (self.lookup)(key).ok_or_else(|| invalid(key, "missing"))
    }

    fn bool(&mut self, key: &str) -> Result<bool, TaskError> {
        match self.get(key)? {
            ParameterValue::Bool(v) => Ok(v),
            _ => Err(invalid(key, "expected a bool")),
        }
    }

    fn double(&mut self, key: &str) -> Result<f64, TaskError> {
        match self.get(key)? {
            ParameterValue::Double(v) => Ok(v),
            ParameterValue::Integer(v) => Ok(v as f64),
            _ => Err(invalid(key, "expected a number")),
        }
    }

    fn string(&mut self, key: &str) -> Result<String, TaskError> {
        match self.get(key)? {
            ParameterValue::String(v) => Ok(v.to_string()),
            _ => Err(invalid(key, "expected a string")),
        }
    }

    fn u32(&mut self, key: &str) -> Result<u32, TaskError> {
        match self.get(key)? {
            ParameterValue::Integer(v) => {
                u32::try_from(v).map_err(|_| invalid(key, "expected an integer in 0..=u32::MAX"))
            }
            _ => Err(invalid(key, "expected an integer")),
        }
    }

    fn range(&mut self, key: &str) -> Result<Range<u32>, TaskError> {
        let ParameterValue::IntegerArray(v) = self.get(key)? else {
            return Err(invalid(key, "expected an integer array"));
        };
        let bad = || invalid(key, "expected [begin, end] of integers in 0..=u32::MAX");
        match *v {
            [begin, end] => {
                Ok(u32::try_from(begin).map_err(|_| bad())?
                    ..u32::try_from(end).map_err(|_| bad())?)
            }
            _ => Err(bad()),
        }
    }

    fn choice<T: Copy>(&mut self, key: &str, options: &[(&str, T)]) -> Result<T, TaskError> {
        let value = self.string(key)?;
        options
            .iter()
            .find(|(name, _)| *name == value)
            .map(|(_, v)| *v)
            .ok_or_else(|| {
                let names: Vec<&str> = options.iter().map(|(n, _)| *n).collect();
                invalid(
                    key,
                    &format!("invalid value '{value}' (expected {})", names.join(" | ")),
                )
            })
    }

    fn mark(&mut self, name: &str) -> Result<MarkSettings, TaskError> {
        let k = |field: &str| format!("{name}.{field}");
        Ok(MarkSettings {
            enabled: self.bool(&k("enabled"))?,
            roi: Roi {
                x: self.range(&k("roi.x"))?,
                y: self.range(&k("roi.y"))?,
            },
            instance_select: self.choice(
                &k("instance_select"),
                &[
                    ("union", InstanceSelect::Union),
                    ("largest", InstanceSelect::Largest),
                ],
            )?,
            min_extent_px: self.u32(&k("min_extent_px"))?,
            feature: Feature {
                row: self.choice(
                    &k("feature.row"),
                    &[
                        ("bbox_center", RowFeature::BboxCenter),
                        ("bbox_top", RowFeature::BboxTop),
                        ("bbox_bottom", RowFeature::BboxBottom),
                        ("centroid", RowFeature::Centroid),
                    ],
                )?,
                col: self.choice(
                    &k("feature.col"),
                    &[
                        ("bbox_center", ColFeature::BboxCenter),
                        ("bbox_left", ColFeature::BboxLeft),
                        ("bbox_right", ColFeature::BboxRight),
                        ("centroid", ColFeature::Centroid),
                    ],
                )?,
            },
            target: Target {
                row_px: self.double(&k("target.row_px"))?,
                col_px: self.double(&k("target.col_px"))?,
                offset_x_opt_m: self.double(&k("target.offset_x_opt_m"))?,
                offset_y_opt_m: self.double(&k("target.offset_y_opt_m"))?,
            },
            scale: Scale {
                source: self.choice(
                    &k("scale.source"),
                    &[
                        ("known_height", ScaleSource::KnownHeight),
                        ("known_width", ScaleSource::KnownWidth),
                        ("fixed", ScaleSource::Fixed),
                        ("mark_a", ScaleSource::MarkA),
                    ],
                )?,
                known_height_m: Some(self.double(&k("scale.known_height_m"))?),
                known_width_m: Some(self.double(&k("scale.known_width_m"))?),
                fixed_m_per_px: Some(self.double(&k("scale.fixed_m_per_px"))?),
            },
        })
    }
}

fn invalid(key: &str, reason: &str) -> TaskError {
    TaskError::Param {
        key: key.to_owned(),
        reason: reason.to_owned(),
    }
}

pub fn from_params<F>(lookup: F) -> Result<TaskParams, TaskError>
where
    F: FnMut(&str) -> Option<ParameterValue>,
{
    let mut r = Reader { lookup };
    let settings = Settings {
        mark_a: r.mark("mark_a")?,
        mark_b: r.mark("mark_b")?,
    };
    let output_frame = r.choice(
        "output_frame",
        &[
            ("optical", OutputFrame::Optical),
            ("body", OutputFrame::Body),
        ],
    )?;
    let body_frame_id = r.string("body_frame_id")?;
    if body_frame_id.is_empty() {
        return Err(invalid("body_frame_id", "must not be empty"));
    }
    settings.validate_static()?;
    Ok(TaskParams {
        settings,
        output_frame,
        body_frame_id,
    })
}
