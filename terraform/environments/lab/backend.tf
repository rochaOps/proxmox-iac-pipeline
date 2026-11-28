# Bucket, key and encryption stay out of the code: in CI they come from
# repository variables (-backend-config); locally, from a
# backend.local.tfbackend file that Git ignores.
terraform {
  backend "s3" {
    region       = "ap-northeast-1"
    use_lockfile = true
  }
}
