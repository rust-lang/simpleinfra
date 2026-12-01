include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  name = "bors-staging.rust-lang.net"
}
