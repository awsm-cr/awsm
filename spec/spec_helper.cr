require "spec"
require "file_utils"

# Silence logit during tests
ENV["AWSM_LOG_SILENT"] = "1"

# Ensure spec/fixtures exists for file-based tests
FileUtils.mkdir_p("spec/fixtures")

require "../src/awsm"
