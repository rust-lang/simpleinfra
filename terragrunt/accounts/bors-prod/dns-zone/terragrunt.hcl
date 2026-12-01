include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  name = "bors-prod.rust-lang.net"
}
