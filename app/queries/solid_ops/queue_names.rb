# frozen_string_literal: true

module SolidOps
  # The names of all queues, in order. Hops from one name to the next in the index
  # on queue_name, because DISTINCT reads the index entry of every job.
  module QueueNames
    LIMIT = 100

    def self.all
      names = []
      name = SolidQueue::Job.minimum(:queue_name)

      while name && names.size < LIMIT
        names << name
        name = SolidQueue::Job.where("queue_name > ?", name).minimum(:queue_name)
      end
      names
    end
  end
end
