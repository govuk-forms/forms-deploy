describe "Terraform roots" do
  deployments_dir = File.expand_path("#{__dir__}/../../deployments")
  shared_versions = File.realpath("#{deployments_dir}/../shared/versions.tf")

  # forms/account has account-specific variables, so its inputs.tf is its own file.
  own_inputs = %w[forms/account]

  roots = Dir.glob("#{deployments_dir}/{forms,deploy,integration}/*")
             .select { |dir| File.directory?(dir) }
             .reject { |dir| dir.end_with?("/tfvars") }

  roots.each do |root|
    name = root.delete_prefix("#{deployments_dir}/")

    shared = { "versions.tf" => shared_versions }
    unless own_inputs.include?(name)
      shared["inputs.tf"] = File.realpath("#{File.dirname(root)}/inputs.tf")
    end

    shared.each do |file, target|
      it "#{name}/#{file} is a symlink to the shared file" do
        path = "#{root}/#{file}"
        expect(File.symlink?(path) && File.exist?(path) && File.realpath(path)).to(
          eq(target),
          "#{name}/#{file} is not a symlink to #{target.delete_prefix("#{File.dirname(deployments_dir)}/")}. Restore the symlink and make the change in the shared file.",
        )
      end
    end
  end
end
