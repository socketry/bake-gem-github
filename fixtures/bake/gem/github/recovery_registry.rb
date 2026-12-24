# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "bake/gem/github/registry"

module Bake
	module Gem
		module GitHub
			# Use the real propagation verifier against simulated published content.
			class RecoveryRegistry < Registry
				def initialize(publisher)
					@publisher = publisher
				end
				
				def digest(name, version, platform = "ruby")
					@publisher.remote_digests[platform]
				end
				
				private
				
				def get(url)
					raise "Registry verification failed" if @publisher.fail_registry
					
					JSON.generate([{bundle: {mediaType: "test"}}])
				end
			end
		end
	end
end
