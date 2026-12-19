use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use anyhow::{Context, Result};

use crate::derivation::Derivation;

#[derive(Clone)]
pub struct BuildtimeInput(pub BTreeMap<String, Derivation>);

impl BuildtimeInput {
    pub fn from_file(path: &Path) -> Result<Self> {
        let content =
            fs::read(path).with_context(|| format!("Failed to open {}", path.display()))?;
        let buildtime_input_json: Vec<Derivation> = serde_json::from_slice(&content)
            .with_context(|| format!("Failed to parse buildtime input at {}", path.display()))?;
        Ok(Self::from_derivations(buildtime_input_json))
    }

    /// Index derivations by store path. A derivation found by the walk is preferred over one
    /// that only describes the same path, in whichever order they come.
    fn from_derivations(derivations: Vec<Derivation>) -> Self {
        let mut m: BTreeMap<String, Derivation> = BTreeMap::new();
        for derivation in derivations {
            if derivation.described && m.contains_key(&derivation.path) {
                continue;
            }
            m.insert(derivation.path.clone(), derivation);
        }
        Self(m)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn derivation(path: &str, version: &str, described: bool) -> Derivation {
        Derivation {
            path: path.to_string(),
            version: Some(version.to_string()),
            described,
            ..Derivation::default()
        }
    }

    #[test]
    fn the_walk_wins_over_a_description() {
        let path = "/nix/store/bqwmxjkrkmn1kqivq4pr053j68biq4k4-mailcap-2.1.54";
        for derivations in [
            vec![
                derivation(path, "walked", false),
                derivation(path, "described", true),
            ],
            vec![
                derivation(path, "described", true),
                derivation(path, "walked", false),
            ],
        ] {
            let input = BuildtimeInput::from_derivations(derivations);
            assert_eq!(
                input.0.get(path).and_then(|d| d.version.clone()),
                Some("walked".to_string())
            );
        }
    }
}
