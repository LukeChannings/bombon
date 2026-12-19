use std::path::PathBuf;

use anyhow::Result;
use clap::Parser;

use crate::transform::{Inclusion, transform};

#[derive(Parser)]
pub struct Cli {
    /// Include buildtime dependencies in output
    #[arg(long)]
    include_buildtime_dependencies: bool,

    /// Leave out a runtime store path that no derivation describes, instead of guessing its
    /// name and version from the store path.
    #[arg(long)]
    no_store_path_fallback: bool,

    /// Keep a component that shares its purl with another one, like another output of the same
    /// derivation, instead of only the first.
    #[arg(long)]
    no_deduplicate: bool,

    /// Regex pattern of store paths to exclude from the final SBOM.
    ///
    /// Can be given multiple times to exclude multiple patterns.
    #[arg(short, long)]
    exclude: Vec<String>,

    /// Data to derive the serial number of the SBOM from.
    ///
    /// The same seed always yields the same serial number.
    #[arg(long)]
    serial_number_seed: String,

    /// Path to target derivation
    target: String,

    /// Path to JSON containing the buildtime input
    buildtime_input: PathBuf,

    /// Path to a newline separated .txt file containing the runtime input
    runtime_input: PathBuf,

    /// Path to write the SBOM to
    output: PathBuf,
}

impl Cli {
    pub fn call(self) -> Result<()> {
        transform(
            &Inclusion {
                buildtime_dependencies: self.include_buildtime_dependencies,
                store_path_fallback: !self.no_store_path_fallback,
                duplicate_purls: self.no_deduplicate,
            },
            &self.exclude,
            &self.serial_number_seed,
            &self.target,
            &self.buildtime_input,
            &self.runtime_input,
            &self.output,
        )
    }
}
